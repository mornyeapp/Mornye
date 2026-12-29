import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/shared_axis_page_switch.dart';

const _motion = AppMotionSpec(Duration(milliseconds: 300), Curves.easeOut);

void main() {
  late PageController controller;
  late List<int> built;

  setUp(() {
    controller = PageController();
    built = [];
  });
  tearDown(() => controller.dispose());

  Future<void> pump(
    WidgetTester tester, {
    Size view = const Size(400, 800),
    bool reducedMotion = false,
    bool visible = true,
    MaterialMotionTier tier = MaterialMotionTier.flagship,
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view.physicalSize = view;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (_, child) => MaterialMotionScope(
          tier: tier,
          child: TickerMode(enabled: visible, child: child!),
        ),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: Directionality(
              textDirection: direction,
              child: SharedAxisPageSwitch(
                controller: controller,
                child: PageView.builder(
                  controller: controller,
                  itemCount: 4,
                  itemBuilder: (context, index) {
                    built.add(index);
                    return Center(child: Text('page $index'));
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    built.clear();
  }

  double opacity(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find
            .descendant(
              of: find.byType(SharedAxisPageSwitch),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;

  /// How far the pages are drawn from where they lie.
  double shift(WidgetTester tester) =>
      tester.getTopLeft(find.byType(PageView)).dx -
      tester.getTopLeft(find.byType(SharedAxisPageSwitch)).dx;

  void go(int page) =>
      SharedAxisPageSwitch.animateToPage(controller, page, motion: _motion);

  /// Pumps 8 ms frames until the switch is at rest and returns how long.
  Future<Duration> settle(WidgetTester tester) async {
    var took = Duration.zero;
    while (opacity(tester) != 1 || shift(tester) != 0) {
      await tester.pump(const Duration(milliseconds: 8));
      took += const Duration(milliseconds: 8);
      expect(took, lessThan(const Duration(seconds: 2)));
    }
    return took;
  }

  testWidgets('a pick fades out toward the page, then the page in from the '
      'other side, without the pages between', (tester) async {
    await pump(tester);
    go(3);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(find.text('page 0'), findsOneWidget);
    expect(opacity(tester), inExclusiveRange(0, 1));
    // A later page lies to the right, so the page shown leaves to the left.
    expect(shift(tester), lessThan(0));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('page 3'), findsOneWidget);
    expect(shift(tester), greaterThan(0));
    expect(shift(tester), lessThanOrEqualTo(SharedAxisPageSwitch.distance));
    var lastOpacity = opacity(tester);
    var took = const Duration(milliseconds: 111);
    while (opacity(tester) != 1 || shift(tester) != 0) {
      await tester.pump(const Duration(milliseconds: 8));
      took += const Duration(milliseconds: 8);
      // In on springs: the fade never passes 1, the slide by under a pixel.
      expect(opacity(tester), greaterThanOrEqualTo(lastOpacity));
      expect(shift(tester), greaterThan(-1));
      lastOpacity = opacity(tester);
    }
    expect(took, lessThanOrEqualTo(const Duration(milliseconds: 500)));
    expect(built, isNot(contains(1)));
    expect(built, isNot(contains(2)));
    expect(controller.page, 3);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('no frame of a pick is blank', (tester) async {
    await pump(tester);
    go(2);
    await tester.pump();
    var frames = 0;
    do {
      await tester.pump(const Duration(milliseconds: 16));
      // The page leaving or the page picked is always on screen.
      expect(opacity(tester), greaterThan(0.02), reason: 'frame $frames');
      expect(++frames, lessThan(60));
    } while (opacity(tester) != 1 || shift(tester) != 0);
    expect(controller.page, 2);
  });

  testWidgets('the exit hands off as soon as the last pixel fades', (
    tester,
  ) async {
    await pump(tester);
    go(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    await tester.pump(const Duration(microseconds: 44999));
    // The old page is already transparent after rounding to 8-bit alpha.
    expect(controller.page, 1);
    expect((opacity(tester) * 255).round(), greaterThan(0));
    await settle(tester);
  });

  testWidgets('two 120 Hz steps reach the first 60 Hz pose', (tester) async {
    addTearDown(tester.view.display.resetRefreshRate);
    await pump(tester);
    Future<void> pick(double hz, int page) async {
      tester.view.display.refreshRate = hz;
      go(page);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      await tester.pump(const Duration(milliseconds: 45));
      expect(controller.page, page);
    }

    await pick(60, 1);
    final shown = opacity(tester);
    final offset = shift(tester);
    await settle(tester);
    await pick(120, 2);
    expect((opacity(tester) * 255).round(), greaterThan(0));
    expect(opacity(tester), lessThan(shown));
    expect(shift(tester), greaterThan(offset));
    await tester.pump(const Duration(microseconds: 8334));
    expect(opacity(tester), closeTo(shown, 0.00002));
    expect(shift(tester), closeTo(offset, 0.001));
    await settle(tester);
  });

  testWidgets('a fast display never hands off to a blank slow fade', (
    tester,
  ) async {
    addTearDown(tester.view.display.resetRefreshRate);
    addTearDown(() => MotionPace.speed = 1);
    await pump(tester);
    tester.view.display.refreshRate = 480;
    MotionPace.speed = 0.5;
    go(1);
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 45));
    }
    expect(controller.page, 1);
    expect((opacity(tester) * 255).round(), 1);
    await settle(tester);
  });

  testWidgets('a slow first frame does not skip the page leaving', (
    tester,
  ) async {
    await pump(tester);
    go(2);
    await tester.pump();
    // The frame a pick rebuilds the pages in can take long on a phone.
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('page 0'), findsOneWidget);
    expect(opacity(tester), inExclusiveRange(0.02, 1));
    var frames = 0;
    while (find.text('page 0').evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(++frames, lessThanOrEqualTo(3));
    }
    expect(frames, greaterThanOrEqualTo(2));
    await settle(tester);
    expect(controller.page, 2);
  });

  testWidgets('a late first frame keeps the new page coming in', (
    tester,
  ) async {
    await pump(tester);
    go(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.page, 2);
    final first = shift(tester);
    final shown = opacity(tester);
    await tester.pump(const Duration(milliseconds: 150));
    expect(shift(tester), inExclusiveRange(first * 0.5, first));
    expect(opacity(tester), inExclusiveRange(shown, 0.65));
    await settle(tester);
  });

  testWidgets('a missed tick after handoff does not skip the incoming slide', (
    tester,
  ) async {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    await pump(tester);
    go(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    await tester.pump(const Duration(milliseconds: 45));
    expect(controller.page, 2);
    const tick = Duration(microseconds: 8333);
    for (var i = 0; i < 7; i++) {
      await tester.pump(tick);
    }
    final start = shift(tester);
    await tester.pump(tick);
    final before = shift(tester);
    await tester.pump(tick * 4);
    expect(before - shift(tester), inExclusiveRange(0, 2 * (start - before)));
    await settle(tester);
    expect(controller.page, 2);
  });

  testWidgets('a slide moves the pager without rebuilding its animation', (
    tester,
  ) async {
    await pump(tester);
    go(2);
    await tester.pump();
    final atRest = shift(tester);
    var builds = 0;
    final old = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      old?.call(element, builtOnce);
      if (element.widget is AnimatedBuilder &&
          element.findAncestorWidgetOfExactType<SharedAxisPageSwitch>() !=
              null) {
        builds++;
      }
    };
    try {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    } finally {
      debugOnRebuildDirtyWidget = old;
    }
    expect(shift(tester), lessThan(atRest));
    expect(builds, 0);
    await settle(tester);
  });

  testWidgets('right to left reading slides the other way', (tester) async {
    await pump(tester, direction: TextDirection.rtl);
    go(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(shift(tester), greaterThan(0));
    await tester.pump(const Duration(milliseconds: 66));
    expect(find.text('page 2'), findsOneWidget);
    expect(shift(tester), lessThan(0));
    await settle(tester);
    go(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(shift(tester), lessThan(0));
    await settle(tester);
    expect(controller.page, 0);
  });

  testWidgets('a pick during a switch goes on from what is on screen', (
    tester,
  ) async {
    await pump(tester);
    go(3);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final fading = opacity(tester);
    // Picked while fading out: the fade goes on and lands on the new page.
    go(1);
    await tester.pump();
    expect(opacity(tester), lessThanOrEqualTo(fading));
    await tester.pump(const Duration(milliseconds: 70));
    expect(find.text('page 1'), findsOneWidget);
    expect(built, isNot(contains(3)));
    // Picked while fading in: it fades out from where it got to.
    await tester.pump(const Duration(milliseconds: 40));
    final arriving = opacity(tester);
    expect(arriving, inExclusiveRange(0, 1));
    go(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 8));
    expect(opacity(tester), lessThan(arriving));
    await settle(tester);
    expect(controller.page, 2);
    await tester.pumpAndSettle();
  });

  testWidgets('returning mid-exit brings the same page back from its pose', (
    tester,
  ) async {
    await pump(tester);
    go(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    final dimmed = opacity(tester);
    final left = shift(tester);
    expect(dimmed, inExclusiveRange(0, 1));
    expect(left, lessThan(0));
    go(0);
    await tester.pump();
    expect(opacity(tester), closeTo(dimmed, 0.001));
    expect(shift(tester), closeTo(left, 0.001));
    await tester.pump(const Duration(milliseconds: 16));
    expect(opacity(tester), greaterThan(dimmed));
    expect(shift(tester), greaterThan(left));
    await settle(tester);
    expect(opacity(tester), 1);
    expect(shift(tester), 0);
    expect(controller.page, 0);
    expect(built, isNot(contains(2)));
  });

  testWidgets('a new pick can interrupt a return without a jump', (
    tester,
  ) async {
    await pump(tester, direction: TextDirection.rtl);
    go(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 44));
    final farthest = shift(tester);
    go(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    final during = shift(tester);
    expect(during, inExclusiveRange(0, farthest));
    go(3);
    await tester.pump();
    expect(shift(tester), closeTo(during, 0.001));
    await settle(tester);
    expect(controller.page, 3);
    expect(shift(tester), 0);
    expect(opacity(tester), 1);
    expect(built, isNot(contains(1)));
  });

  testWidgets('a finger on the pages while one comes in takes them as is', (
    tester,
  ) async {
    await pump(tester);
    go(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('page 1'), findsOneWidget);
    expect(opacity(tester), lessThan(1));
    final visible = opacity(tester);
    final x = shift(tester);
    final gesture = await tester.startGesture(const Offset(200, 400));
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(opacity(tester), visible);
    expect(shift(tester), x);
    await gesture.moveBy(const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.page, inExclusiveRange(1, 2));
    expect(opacity(tester), greaterThan(visible));
    expect(shift(tester), lessThan(x));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(opacity(tester), 1);
    expect(shift(tester), 0);
  });

  testWidgets('a low tier picks directly and keeps an interactive swipe', (
    tester,
  ) async {
    await pump(tester, tier: MaterialMotionTier.low);
    go(3);
    await tester.pump();
    expect(controller.page, 3);
    expect(built, [3]);
    expect(opacity(tester), 1);
    expect(shift(tester), 0);
    final finger = await tester.startGesture(const Offset(25, 400));
    await finger.moveBy(const Offset(35, 0));
    await finger.moveBy(const Offset(245, 0));
    await tester.pump();
    expect(controller.page, inExclusiveRange(2, 3));
    await finger.up();
    await tester.pumpAndSettle();
    expect(controller.page, 2);
  });

  for (final hidden in [false, true]) {
    testWidgets('a switch settles when its budget drops (hidden: $hidden)', (
      tester,
    ) async {
      await pump(tester, tier: MaterialMotionTier.mid);
      go(2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(opacity(tester), inExclusiveRange(0, 1));
      await pump(
        tester,
        tier: hidden ? MaterialMotionTier.mid : MaterialMotionTier.low,
        visible: !hidden,
      );
      await tester.pump();
      expect(controller.page, 2);
      expect(opacity(tester), 1);
      expect(shift(tester), 0);
      go(1);
      await tester.pump();
      expect(controller.page, 1);
      await pump(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expect(shift(tester), 0);
      expect(opacity(tester), 1);
    });
  }

  testWidgets('reduced motion shows the page at once', (tester) async {
    await pump(tester, reducedMotion: true);
    go(2);
    await tester.pump();
    expect(find.text('page 2'), findsOneWidget);
    expect(opacity(tester), 1);
    expect(built, [2]);
  });

  testWidgets('enabling reduced motion during a switch shows its target', (
    tester,
  ) async {
    await pump(tester);
    for (final page in [2, 1]) {
      go(page);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      if (page == 1) await tester.pump(const Duration(milliseconds: 50));
      expect(opacity(tester), inExclusiveRange(0, 1));
      await pump(tester, reducedMotion: true);
      await tester.pump();
      expect(controller.page, page);
      expect(opacity(tester), 1);
      expect(shift(tester), 0);
      await pump(tester);
    }
  });

  testWidgets('a Material tablet switches without the page between', (
    tester,
  ) async {
    await pump(tester, view: const Size(800, 1200));
    go(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(opacity(tester), lessThan(1));
    await tester.pumpAndSettle();
    expect(controller.page, 2);
    expect(built, isNot(contains(1)));
  });

  testWidgets('a TV scrolls to the page as before', (tester) async {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    await pump(tester, view: const Size(960, 540));
    go(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(controller.page, inExclusiveRange(0, 2));
    expect(opacity(tester), 1);
    await tester.pumpAndSettle();
    expect(controller.page, 2);
    expect(built, contains(1));
  });

  testWidgets('the switch follows the animation speed', (tester) async {
    addTearDown(() => MotionPace.speed = 1);
    final took = <double, Duration>{};
    for (final speed in [1.0, 0.5]) {
      MotionPace.speed = speed;
      await pump(tester);
      go(controller.page!.round() == 0 ? 1 : 0);
      await tester.pump();
      took[speed] = await settle(tester);
    }
    expect(
      took[0.5]!.inMilliseconds,
      closeTo(took[1.0]!.inMilliseconds * 2, 40),
    );
  });
}
