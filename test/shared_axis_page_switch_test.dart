import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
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
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view.physicalSize = view;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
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
  double shift(WidgetTester tester) => tester
      .widget<Transform>(
        find
            .descendant(
              of: find.byType(SharedAxisPageSwitch),
              matching: find.byType(Transform),
            )
            .first,
      )
      .transform
      .getTranslation()
      .x;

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
    final gesture = await tester.startGesture(const Offset(200, 400));
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(opacity(tester), 1);
    expect(shift(tester), 0);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion shows the page at once', (tester) async {
    await pump(tester, reducedMotion: true);
    go(2);
    await tester.pump();
    expect(find.text('page 2'), findsOneWidget);
    expect(opacity(tester), 1);
    expect(built, [2]);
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
