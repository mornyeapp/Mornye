import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart'
    show RenderRepaintBoundary, RenderTransform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/adaptive_layout.dart' show AdaptiveUiScaler;
import 'package:mornye/utils/android_tv.dart' show debugAndroidTvOverride;

import 'support/painted_objects.dart';

final _navigatorKey = GlobalKey<NavigatorState>();

const _phone = Size(412, 915);

Future<void> _pumpApp(
  WidgetTester tester,
  ThemeData theme, {
  bool reducedMotion = false,
  Size? size,
  double? interfaceSize,
  Widget home = const Scaffold(body: Text('home')),
}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  Widget motion(BuildContext context, Widget child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
    child: child,
  );
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: _navigatorKey,
      theme: theme,
      // With an [interfaceSize] the app is laid out in a scaled window.
      builder: (context, child) => interfaceSize == null
          ? motion(context, child!)
          : AdaptiveUiScaler(
              userScale: interfaceSize,
              child: Builder(builder: (context) => motion(context, child!)),
            ),
      home: home,
    ),
  );
}

void _push(String label) {
  _navigatorKey.currentState!.push(
    SteadyPageRoute<void>(
      builder: (_) => Scaffold(body: Center(child: Text(label))),
    ),
  );
}

RenderTransform _tabTransform(WidgetTester tester) =>
    tester.renderObject(find.byType(PictureScaleTransition));

double _tabScale(WidgetTester tester) {
  final box = _tabTransform(tester);
  return box.child!.getTransformTo(box).entry(0, 0);
}

PageTransitionsBuilder _builderFor(ThemeData theme, TargetPlatform platform) {
  final builder = theme.pageTransitionsTheme.builders[platform];
  expect(builder, isA<ReducedMotionPageTransitionsBuilder>());
  return (builder! as ReducedMotionPageTransitionsBuilder).builder;
}

/// Frames that come on time: a longer step reads as a late frame.
Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Whether a transform above [label] moves it as a picture.
bool _pictureAbove(WidgetTester tester, String label) => tester
    .widgetList<Transform>(
      find.ancestor(of: find.text(label), matching: find.byType(Transform)),
    )
    .any((transform) => transform.filterQuality != null);

double _opacityAbove(WidgetTester tester, String label) => tester
    .widgetList<FadeTransition>(
      find.ancestor(
        of: find.text(label),
        matching: find.byType(FadeTransition),
      ),
    )
    .fold(1.0, (opacity, fade) => opacity * fade.opacity.value);

/// How much of the page holding [label] shows through the veils and scrims
/// laid over it.
double _shownBelow(WidgetTester tester, String label) => tester
    .widgetList<DecoratedBox>(
      find.ancestor(of: find.text(label), matching: find.byType(DecoratedBox)),
    )
    .where((box) => box.position == DecorationPosition.foreground)
    .map((box) => (box.decoration as BoxDecoration).color?.a ?? 0)
    .fold(1.0, (shown, veil) => shown * (1 - veil));

void main() {
  final material = AppTheme.light();
  final mornye = MornyeTheme.build(Brightness.light);

  test('page pushes and pops follow the Animation speed', () {
    addTearDown(() => MotionPace.speed = 1);
    for (final theme in [material, mornye]) {
      for (final platform in TargetPlatform.values) {
        final builder = theme.pageTransitionsTheme.builders[platform];
        if (builder == null) continue;
        MotionPace.speed = 1;
        final push = builder.transitionDuration;
        final pop = builder.reverseTransitionDuration;
        expect(push, _builderFor(theme, platform).transitionDuration);
        MotionPace.speed = 2;
        expect(builder.transitionDuration, push * 0.5);
        expect(builder.reverseTransitionDuration, pop * 0.5);
      }
    }
  });

  test('every platform has a builder in both styles', () {
    for (final platform in [
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      final materialBuilder = _builderFor(material, platform);
      final mornyeBuilder = _builderFor(mornye, platform);
      expect(materialBuilder, isNot(isA<ZoomPageTransitionsBuilder>()));
      expect(
        materialBuilder,
        isNot(isA<PredictiveBackPageTransitionsBuilder>()),
      );
      expect(mornyeBuilder, isNot(isA<PredictiveBackPageTransitionsBuilder>()));
      final desktop =
          platform == TargetPlatform.macOS ||
          platform == TargetPlatform.windows ||
          platform == TargetPlatform.linux;
      if (desktop) {
        expect(materialBuilder, isA<DesktopPageTransitionsBuilder>());
        expect(mornyeBuilder, isA<MornyeDesktopPageTransitionsBuilder>());
      } else {
        expect(mornyeBuilder, isA<CupertinoPageTransitionsBuilder>());
      }
    }
    expect(
      _builderFor(material, TargetPlatform.android),
      isA<MaterialPhonePageTransitionsBuilder>(),
    );
  });

  testWidgets('a Material Android push that starts late does not leap in', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      material.copyWith(platform: TargetPlatform.android),
      size: _phone,
    );
    final width = tester.getSize(find.byType(Scaffold)).width;
    _push('page');
    await tester.pump();
    // The page's first frame took a third of the transition.
    await tester.pump(const Duration(milliseconds: 120));
    final first = tester.getTopLeft(find.byType(Scaffold).last).dx;
    // Shown one frame in, with the page below it one frame out.
    expect(first, greaterThan(width / 3 * 0.95));
    expect(_opacityAbove(tester, 'page'), inInclusiveRange(0, 0.6));
    expect(
      tester.getTopLeft(find.byType(Scaffold).first).dx,
      inExclusiveRange(-width * 0.25 * 0.05, 0),
    );
    // Then it moves every frame, and plays whole: it is still arriving when
    // the transition's own time is over.
    var last = first;
    for (var frame = 0; frame < 15; frame++) {
      await _frames(tester, 1);
      final left = tester.getTopLeft(find.byType(Scaffold).last).dx;
      expect(left, lessThan(last));
      last = left;
    }
    expect(last, greaterThan(0));
    await _frames(tester, 8);
    expect(tester.getTopLeft(find.byType(Scaffold).last).dx, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('Material Android pushes a solid page and pops it as a card', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      material.copyWith(platform: TargetPlatform.android),
      size: _phone,
    );
    final width = tester.getSize(find.byType(Scaffold)).width;
    _push('page');
    await tester.pump();
    // Faint while it moves fastest: its opacity follows its way in.
    await _frames(tester, 2);
    expect(_opacityAbove(tester, 'page'), inExclusiveRange(0, 0.25));
    await _frames(tester, 1);

    expect(find.byType(SnapshotWidget), findsNothing);
    expect(_opacityAbove(tester, 'page'), inExclusiveRange(0, 1));
    final arriving = tester.getTopLeft(find.byType(Scaffold).last).dx;
    expect(arriving, inExclusiveRange(0, width / 3));
    // The page it covers moves the other way.
    expect(tester.getTopLeft(find.byType(Scaffold).first).dx, lessThan(0));

    // Solid long before it lands: no two pages read through each other.
    await _frames(tester, 5);
    expect(_opacityAbove(tester, 'page'), 1);
    expect(tester.getTopLeft(find.byType(Scaffold).last).dx, greaterThan(0));

    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(Scaffold).last).dx, 0);
    expect(_pictureAbove(tester, 'page'), isFalse);

    _navigatorKey.currentState!.pop();
    await tester.pump();
    await _frames(tester, 8);
    // The card has drawn in but hardly moved, and stays solid.
    final card = tester.getRect(find.byType(Scaffold).last);
    expect(card.width, lessThan(width));
    expect(card.center.dx, lessThan(width * 0.6));
    expect(_opacityAbove(tester, 'page'), 1);
    // It is scaled as a picture of the live page, not text at a new size.
    expect(_pictureAbove(tester, 'page'), isTrue);
    expect(find.byType(SnapshotWidget), findsNothing);
    // A third of the way in time, the page below is most of the way back.
    expect(
      tester.getTopLeft(find.byType(Scaffold).first).dx,
      inInclusiveRange(-width * 0.25 * 0.3, 0),
    );

    await tester.pumpAndSettle();
    expect(find.text('page'), findsNothing);
    expect(tester.getTopLeft(find.byType(Scaffold)).dx, 0);
  });

  testWidgets(
    'a phone page keeps its stride when a fast display reports 60 Hz',
    (tester) async {
      tester.view.display.refreshRate = 60;
      addTearDown(tester.view.display.resetRefreshRate);
      await _pumpApp(
        tester,
        material.copyWith(platform: TargetPlatform.android),
        size: const Size(390, 844),
      );

      Future<double> stride(int ticks) async {
        _push('page');
        await tester.pump();
        // During Settings entry, the first few frames arrive at 120 Hz.
        // A long raster frame can then land at the steepest part of the curve.
        const tick = Duration(microseconds: 8333);
        for (var i = 0; i < 5; i++) {
          await tester.pump(tick);
        }
        final card = find.byType(Scaffold).last;
        final from = tester.getTopLeft(card);
        await tester.pump(tick * ticks);
        final to = tester.getTopLeft(card);
        await tester.pumpAndSettle();
        _navigatorKey.currentState!.pop();
        await tester.pumpAndSettle();
        return (to - from).distance;
      }

      final regular = await stride(1);
      final delayed = await stride(3);
      expect(regular, greaterThan(0));
      expect(delayed, closeTo(regular, .01));
    },
  );

  testWidgets('a Material phone push hides the page below before the new '
      'one is solid', (tester) async {
    await _pumpApp(
      tester,
      material.copyWith(platform: TargetPlatform.android),
      size: _phone,
    );
    _push('page');
    await tester.pump();
    var arrived = false;
    while (find.text('home').evaluate().isNotEmpty) {
      // A route lays out offstage for its first frame.
      if (find.text('page').evaluate().isEmpty) {
        await _frames(tester, 1);
        continue;
      }
      final arriving = _opacityAbove(tester, 'page');
      final below = _shownBelow(tester, 'home');
      // Never two pages read through each other, and never a blank frame.
      expect(arriving > 0.3 && below > 0.3, isFalse);
      expect(arriving + below, greaterThan(0.25));
      // Once the new page is solid, its last few dp uncover nothing.
      if (arriving == 1) {
        arrived = true;
        expect(below, 0);
      }
      await _frames(tester, 1);
      if (tester.binding.hasScheduledFrame == false) break;
    }
    expect(arrived, isTrue);
  });

  for (final opaque in [true, false]) {
    testWidgets('a Material Android push skips the page behind a solid veil '
        '(opaque: $opaque)', (tester) async {
      const key = Key('covered page');
      final title = ValueNotifier('home');
      addTearDown(title.dispose);
      var ticks = 0;
      await _pumpApp(
        tester,
        material.copyWith(
          platform: TargetPlatform.android,
          scaffoldBackgroundColor: opaque ? Colors.white : Colors.white70,
        ),
        size: _phone,
        home: RepaintBoundary(
          key: key,
          child: Scaffold(
            body: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(seconds: 1),
              builder: (_, value, child) {
                ticks++;
                return child!;
              },
              child: ValueListenableBuilder(
                valueListenable: title,
                builder: (_, value, _) => Text(value),
              ),
            ),
          ),
        ),
      );
      final page = tester.renderObject(find.byKey(key));
      final home = tester.state(find.byType(Scaffold));
      _push('page');
      await tester.pump();
      await _frames(tester, 2);
      expect(_shownBelow(tester, 'home'), greaterThan(0));
      expect(page.debugLayer!.attached, isTrue);

      // Sample the part of the push after the veil finishes fading in.
      await _frames(tester, 2);
      expect(_shownBelow(tester, 'home'), opaque ? 0 : greaterThan(0));
      var framesInScene = 0;
      ticks = 0;
      final before = tester.getTopLeft(find.text('home'));
      final built = await builtWidgets(() async {
        for (var frame = 0; frame < 32; frame++) {
          await tester.pump(const Duration(microseconds: 8333));
          if (page.debugLayer!.attached) framesInScene++;
        }
      });
      // Geometry still moves for Hero lookups, even under a solid veil.
      expect(tester.getTopLeft(find.text('home')).dx, lessThan(before.dx));
      expect(
        (
          built.where((type) => type == Visibility).length,
          built.where((type) => type == SlideTransition).length,
        ),
        (0, 0),
      );
      expect(find.text('home'), findsOneWidget);
      expect(framesInScene, opaque ? 0 : 32);
      expect(ticks, opaque ? 0 : 32);

      title.value = 'updated';
      await tester.pumpAndSettle();
      _navigatorKey.currentState!.pop();
      ticks = 0;
      await tester.pump();
      await _frames(tester, 1);
      expect(page.debugLayer!.attached, isTrue);
      expect(ticks, greaterThan(0));
      expect(find.text('updated'), findsOneWidget);
      expect(tester.state(find.byType(Scaffold).first), same(home));
      await tester.pumpAndSettle();
    });
  }

  for (final tv in [false, true]) {
    testWidgets('Material Android slides from the left in RTL (TV: $tv)', (
      tester,
    ) async {
      debugAndroidTvOverride = tv;
      addTearDown(() => debugAndroidTvOverride = null);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: _navigatorKey,
          theme: material.copyWith(platform: TargetPlatform.android),
          builder: (_, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
          home: const Scaffold(body: Text('home')),
        ),
      );
      final pages = find.byType(Scaffold);
      final center = tester.getCenter(pages).dx;
      _push('page');
      await tester.pump();
      await _frames(tester, 5);
      expect(tester.getCenter(pages.last).dx, lessThan(center));
      expect(tester.getCenter(pages.first).dx, greaterThan(center));
      expect(_shownBelow(tester, 'home'), tv ? greaterThan(0) : 0);
      await tester.pumpAndSettle();
      expect(tester.getCenter(pages).dx, center);
      _navigatorKey.currentState!.pop();
      await tester.pump();
      await _frames(tester, 7);
      expect(tester.getCenter(pages.last).dx, lessThan(center));
      await tester.pumpAndSettle();
      expect(tester.getCenter(pages).dx, center);
    });
  }

  testWidgets('interrupting a Material phone push resumes the covered page', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      material.copyWith(platform: TargetPlatform.android),
      size: _phone,
    );
    final home = tester.element(find.text('home'));
    for (var i = 0; i < 2; i++) {
      _push('page');
      await tester.pump();
      await _frames(tester, 6);
      expect(_shownBelow(tester, 'home'), 0);
      expect(TickerMode.getValuesNotifier(home).value.enabled, isFalse);

      _navigatorKey.currentState!.pop();
      await tester.pump();
      await _frames(tester, 4);
      expect(_shownBelow(tester, 'home'), greaterThan(0));
      expect(TickerMode.getValuesNotifier(home).value.enabled, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('page'), findsNothing);
    }
  });

  testWidgets('a Material phone push lands as the card a pop leaves as', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      material.copyWith(platform: TargetPlatform.android),
      size: _phone,
    );
    final width = tester.getSize(find.byType(Scaffold)).width;
    bool outlined() => tester
        .widgetList<DecoratedBox>(
          find.ancestor(
            of: find.text('page'),
            matching: find.byType(DecoratedBox),
          ),
        )
        .any(
          (box) =>
              box.position == DecorationPosition.foreground &&
              (box.decoration as BoxDecoration).border != null,
        );
    _push('page');
    await tester.pump();
    await _frames(tester, 3);
    expect(
      tester.getRect(find.byType(Scaffold).last).width,
      lessThan(width - 1),
    );
    expect(outlined(), isTrue);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Scaffold).last).width, width);
    expect(outlined(), isFalse);
  });

  testWidgets('a Material phone pop keeps the page below apart from the '
      'card', (tester) async {
    await _pumpApp(
      tester,
      material.copyWith(platform: TargetPlatform.android),
      size: _phone,
    );
    final width = tester.getSize(find.byType(Scaffold)).width;
    _push('page');
    await tester.pumpAndSettle();
    _navigatorKey.currentState!.pop();
    await tester.pump();
    var outlined = false;
    var frames = 0;
    while (find.text('page').evaluate().isNotEmpty) {
      final card = tester.getRect(find.byType(Scaffold).last);
      final below = _shownBelow(tester, 'home');
      // Solid all the way off, so it is never read through.
      expect(_opacityAbove(tester, 'page'), 1);
      // Under most of the card the page below stays faded to the page
      // colour, whatever that colour is, and clears as the card leaves.
      if (card.left < width / 2) expect(below, lessThanOrEqualTo(0.75));
      if (card.width < width - 1) {
        outlined |= tester
            .widgetList<DecoratedBox>(
              find.ancestor(
                of: find.text('page'),
                matching: find.byType(DecoratedBox),
              ),
            )
            .any(
              (box) =>
                  box.position == DecorationPosition.foreground &&
                  (box.decoration as BoxDecoration).border != null,
            );
      }
      await _frames(tester, 1);
      if (++frames > 40) break;
    }
    expect(outlined, isTrue);
    await tester.pumpAndSettle();
    expect(_shownBelow(tester, 'home'), 1);
  });

  for (final interfaceSize in <double?>[null, 0.8, 1.3]) {
    testWidgets('a wide Android window moves its pages as far as a phone '
        '(interface size: $interfaceSize)', (tester) async {
      await _pumpApp(
        tester,
        material.copyWith(platform: TargetPlatform.android),
        size: const Size(1280, 800),
        interfaceSize: interfaceSize,
      );
      // Distances are in the app's dp; the rects here are window pixels. A
      // tablet's own scale comes on top of the Interface size.
      final scale =
          1280 / MediaQuery.sizeOf(tester.element(find.text('home'))).width;
      _push('page');
      await tester.pump();
      // Its first frame starts about as far in as a large phone's does, and
      // the page below moves no further either.
      await _frames(tester, 1);
      // Measured at the centre: the page lands as a card drawn in around it.
      final first = tester.getCenter(find.byType(Scaffold).last).dx - 640;
      expect(first, inInclusiveRange(150 * scale, 160 * scale));
      var furthest = 0.0;
      for (var frame = 0; frame < 30; frame++) {
        await _frames(tester, 1);
        final pages = find.byType(Scaffold);
        if (pages.evaluate().length < 2) break;
        final dx = tester.getTopLeft(pages.first).dx;
        if (dx < furthest) furthest = dx;
      }
      expect(furthest, inInclusiveRange(-120 * scale, -80 * scale));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(Scaffold).last).dx, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);

      // On Back the card draws in by 32 dp a side at most.
      _navigatorKey.currentState!.pop();
      await tester.pump();
      var narrowest = 1280.0;
      for (var frame = 0; frame < 12; frame++) {
        await _frames(tester, 1);
        final pages = find.byType(Scaffold);
        if (pages.evaluate().length < 2) break;
        final card = tester.getRect(pages.last).width;
        if (card < narrowest) narrowest = card;
      }
      expect(
        narrowest,
        inInclusiveRange(1280 - 64.5 * scale, 1280 - 20 * scale),
      );
      await tester.pumpAndSettle();
    });
  }

  testWidgets('the low motion tier slides a full size page both ways', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialMotionScope(
        tier: MaterialMotionTier.low,
        child: MaterialApp(
          navigatorKey: _navigatorKey,
          theme: material.copyWith(platform: TargetPlatform.android),
          home: const Scaffold(body: Text('home')),
        ),
      ),
    );
    final width = tester.getSize(find.byType(Scaffold)).width;
    _push('second');
    await tester.pump();
    await _frames(tester, 5);
    final page = find.byType(Scaffold).last;
    final arriving = tester.getRect(page);
    expect(arriving.left, inExclusiveRange(0, width));
    expect(arriving.width, closeTo(width, .01));
    expect(_pictureAbove(tester, 'second'), isFalse);
    await tester.pumpAndSettle();
    _navigatorKey.currentState!.pop();
    await tester.pump();
    await _frames(tester, 6);
    final leaving = tester.getRect(page);
    expect(leaving.left, inExclusiveRange(0, width));
    expect(leaving.width, closeTo(width, .01));
    expect(_pictureAbove(tester, 'second'), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('low-end Material Android scales a live card without a filter', (
    tester,
  ) async {
    final label = ValueNotifier('before');
    addTearDown(label.dispose);
    await tester.pumpWidget(
      PageScalePolicy(
        lowEnd: true,
        child: MaterialApp(
          navigatorKey: _navigatorKey,
          theme: material.copyWith(platform: TargetPlatform.android),
          home: const Scaffold(body: Text('home')),
        ),
      ),
    );
    final width = tester.getSize(find.byType(Scaffold)).width;
    _navigatorKey.currentState!.push(
      SteadyPageRoute<void>(
        builder: (_) => Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: label,
            builder: (_, value, _) => Text(value),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _navigatorKey.currentState!.pop();
    await tester.pump();
    await _frames(tester, 8);
    label.value = 'during';
    await tester.pump(const Duration(milliseconds: 16));

    final card = find.byType(Scaffold).last;
    expect(tester.getSize(card).width, width);
    expect(tester.getRect(card).width, inExclusiveRange(width * 0.87, width));
    expect(_pictureAbove(tester, 'during'), isFalse);
    expect(find.text('during'), findsOneWidget);
    expect(find.byType(SnapshotWidget), findsNothing);
    expect(
      find.ancestor(of: card, matching: find.byType(ClipRRect)),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(find.text('during'), findsNothing);
  });

  testWidgets('a wide pane grows into place by a phone\'s few dp', (
    tester,
  ) async {
    Future<double> startsAt(double width) async {
      await tester.pumpWidget(
        Theme(
          data: material,
          child: Center(
            child: SizedBox(
              width: width,
              height: 400,
              child: MaterialTabTransition(
                scale: const AlwaysStoppedAnimation(
                  MaterialTabTransition.enterScale,
                ),
                opacity: kAlwaysCompleteAnimation,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      return _tabScale(tester);
    }

    // A phone's page starts at 0.92; a wider pane's edges move 36 dp.
    expect(await startsAt(412), closeTo(0.92, 0.0001));
    expect(700 * (1 - await startsAt(700)), closeTo(36, 0.01));
  });

  for (final interfaceSize in [0.8, 1.3]) {
    testWidgets('a wide tab page moves 36 dp at interface size '
        '$interfaceSize', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const page = ValueKey('tab page');
      await tester.pumpWidget(
        MaterialApp(
          theme: material,
          builder: (context, child) =>
              AdaptiveUiScaler(userScale: interfaceSize, child: child!),
          home: MaterialTabTransition(
            scale: const AlwaysStoppedAnimation(
              MaterialTabTransition.enterScale,
            ),
            opacity: kAlwaysCompleteAnimation,
            child: const SizedBox.expand(key: page),
          ),
        ),
      );
      // The page is laid out in dp and measured here in window pixels.
      final scale =
          1280 / MediaQuery.sizeOf(tester.element(find.byKey(page))).width;
      final travel = 1280 - tester.getRect(find.byKey(page)).width;
      expect(travel / scale, closeTo(36, 0.01));
    });
  }

  testWidgets('a low Material ceiling fades tabs without scaling their text', (
    tester,
  ) async {
    for (final tier in MaterialMotionTier.values) {
      await tester.pumpWidget(
        MaterialMotionScope(
          tier: tier,
          child: Theme(
            data: material,
            child: SizedBox(
              width: 400,
              child: MaterialTabTransition(
                scale: const AlwaysStoppedAnimation(.93),
                opacity: const AlwaysStoppedAnimation(.6),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      final basic = tier == MaterialMotionTier.low;
      expect(_tabScale(tester), basic ? 1 : lessThan(1));
      expect(
        _tabTransform(tester).filterQuality,
        basic ? null : FilterQuality.low,
      );
      // The shell's colour fades over the page, which needs no layer.
      final layer = tester.widget<FadeTransition>(find.byType(FadeTransition));
      expect(layer.opacity.value, 1);
    }
  });

  testWidgets('Material tabs fade through the solid shell color', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const color = Color(0xff123456);
    final opacity = AnimationController(vsync: tester, value: 0.25);
    addTearDown(opacity.dispose);
    Future<void> show(Color surface, {bool lowEnd = true}) => tester.pumpWidget(
      Theme(
        data: material.copyWith(scaffoldBackgroundColor: surface),
        child: PageScalePolicy(
          lowEnd: lowEnd,
          child: MaterialTabTransition(
            scale: const AlwaysStoppedAnimation(0.92),
            opacity: opacity,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );

    double layer() => tester
        .widget<FadeTransition>(find.byType(FadeTransition))
        .opacity
        .value;
    RenderTransform scale() => _tabTransform(tester);
    final tint = find.byType(CustomPaint);

    await show(color);
    expect(layer(), 1);
    expect(scale().filterQuality, isNull);
    expect(_tabScale(tester), closeTo(0.92, 0.0001));
    expect(
      tester.renderObject(tint),
      paints..rect(color: color.withValues(alpha: 0.75)),
    );
    opacity.value = 0;
    await tester.pump();
    expect(layer(), 0);
    opacity.value = 1;
    await tester.pump();
    expect(layer(), 1);
    expect(tester.renderObject(tint), isNot(paints..rect()));

    opacity.value = 0.25;
    await show(color.withValues(alpha: 0.5));
    expect(layer(), 0.25);
    expect(scale().filterQuality, FilterQuality.low);
    expect(tester.widget<CustomPaint>(tint).foregroundPainter, isNull);
    await show(color, lowEnd: false);
    expect(layer(), 1);
    expect(scale().filterQuality, FilterQuality.low);
    expect(
      tester.renderObject(tint),
      paints..rect(color: color.withValues(alpha: 0.75)),
    );
    expect(find.byType(SnapshotWidget), findsNothing);
  });

  testWidgets('a tab under the shell color looks like a faded tab', (
    tester,
  ) async {
    const size = Size(120, 200);
    const scale = AlwaysStoppedAnimation(MaterialTabTransition.enterScale);
    const shot = Key('shot');
    // Covers, see-through shapes and bare ground, as on a real tab.
    const page = Stack(
      textDirection: TextDirection.ltr,
      children: [
        Positioned(
          left: 10,
          top: 12,
          width: 60,
          height: 60,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [Colors.red, Colors.blue]),
            ),
          ),
        ),
        Positioned(
          left: 40,
          top: 50,
          width: 70,
          height: 90,
          child: ColoredBox(color: Color(0x6600ff40)),
        ),
      ],
    );
    Future<List<int>> pixels(ThemeData theme, Widget tab) async {
      await tester.pumpWidget(
        Theme(
          data: theme,
          child: Center(
            child: RepaintBoundary(
              key: shot,
              child: ColoredBox(
                color: theme.scaffoldBackgroundColor,
                child: SizedBox.fromSize(size: size, child: tab),
              ),
            ),
          ),
        ),
      );
      final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(shot));
      return (await tester.runAsync(() async {
        final image = await box.toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List().toList();
      }))!;
    }

    for (final theme in [material, AppTheme.dark()]) {
      for (final shown in [0.0, .1, .35, .6, .9, 1.0]) {
        final opacity = AlwaysStoppedAnimation(shown);
        final veiled = await pixels(
          theme,
          MaterialTabTransition(opacity: opacity, scale: scale, child: page),
        );
        final faded = await pixels(
          theme,
          FadeTransition(
            opacity: opacity,
            child: const PictureScaleTransition(
              scale: scale,
              filterQuality: FilterQuality.low,
              child: page,
            ),
          ),
        );
        expect(veiled, hasLength(faded.length));
        expect(veiled.toSet().length, greaterThan(shown == 0 ? 0 : 20));
        var furthest = 0;
        for (var i = 0; i < veiled.length; i++) {
          final off = (veiled[i] - faded[i]).abs();
          if (off > furthest) furthest = off;
        }
        // Two roundings of one mix.
        expect(furthest, lessThanOrEqualTo(2), reason: 'at $shown');
      }
    }
  });

  testWidgets('the tab scale follows the active animation without rebuilding', (
    tester,
  ) async {
    final first = AnimationController(vsync: tester, value: 1);
    final next = AnimationController(vsync: tester, value: .93);
    addTearDown(first.dispose);
    addTearDown(next.dispose);
    var taps = 0;
    Future<void> show(Animation<double> scale, FilterQuality? quality) =>
        tester.pumpWidget(
          PictureScaleTransition(
            scale: scale,
            filterQuality: quality,
            child: GestureDetector(
              onTap: () => taps++,
              behavior: HitTestBehavior.opaque,
            ),
          ),
        );
    await show(first, FilterQuality.low);
    final box = _tabTransform(tester);
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is PictureScaleTransition) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    for (var i = 1; i <= 12; i++) {
      first.value = 1 - i * .01;
      await tester.pump(const Duration(microseconds: 8333));
      expect(_tabScale(tester), closeTo(first.value, 1e-6));
      expect(box.filterQuality, FilterQuality.low);
    }
    expect(builds, 0);
    await tester.tapAt(const Offset(5, 5));
    await tester.tapAt(tester.getCenter(find.byType(GestureDetector)));
    await tester.pump();
    expect(taps, 1);
    await show(next, null);
    expect(_tabTransform(tester), same(box));
    expect(box.filterQuality, isNull);
    first.value = .4;
    await tester.pump();
    expect(_tabScale(tester), closeTo(.93, 1e-6));
    await show(next, FilterQuality.low);
    expect(box.filterQuality, FilterQuality.low);
    next.value = 1;
    await tester.pump();
    expect(box.filterQuality, isNull);
    await tester.pumpWidget(const SizedBox());
    next.value = .8;
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a picture scale draws its child as itself at rest', (
    tester,
  ) async {
    FilterQuality? quality() => _tabTransform(tester).filterQuality;

    await tester.pumpWidget(
      const PictureScaleTransition(
        scale: AlwaysStoppedAnimation(0.92),
        child: SizedBox(),
      ),
    );
    expect(quality(), FilterQuality.low);
    await tester.pumpWidget(
      const PageScalePolicy(
        lowEnd: true,
        child: PictureScaleTransition(
          scale: AlwaysStoppedAnimation(0.92),
          child: SizedBox(),
        ),
      ),
    );
    expect(quality(), FilterQuality.low);
    await tester.pumpWidget(
      const PictureScaleTransition(
        scale: AlwaysStoppedAnimation(1),
        child: SizedBox(),
      ),
    );
    expect(quality(), isNull);
  });

  for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets('Material ${platform.name} push fades and slides without a '
        'snapshot and exits shorter', (tester) async {
      await _pumpApp(tester, material.copyWith(platform: platform));
      _push('page');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(SnapshotWidget), findsNothing);
      final opacity = _opacityAbove(tester, 'page');
      expect(opacity, greaterThan(0));
      expect(opacity, lessThan(1));
      final shift = tester.getTopLeft(find.byType(Scaffold).last).dx;
      expect(shift, greaterThan(0));
      expect(shift, lessThanOrEqualTo(32));

      await tester.pumpAndSettle();
      expect(_opacityAbove(tester, 'page'), 1);
      expect(tester.getTopLeft(find.byType(Scaffold).last).dx, 0);

      _navigatorKey.currentState!.pop();
      await tester.pump();
      await _frames(tester, 13);
      expect(find.text('page'), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('Mornye ${platform.name} shows a pushed page at once, fades '
        'a popped one and ignores a mouse drag from the edge', (tester) async {
      await _pumpApp(tester, mornye.copyWith(platform: platform));
      _push('page');
      await tester.pump();
      // At rest on the first frame, with nothing sliding.
      expect(tester.getTopLeft(find.byType(Scaffold).last).dx, 0);
      expect(_opacityAbove(tester, 'page'), 1);
      expect(
        find.ancestor(
          of: find.text('page'),
          matching: find.byType(CupertinoPageTransition),
        ),
        findsNothing,
      );
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);

      final gesture = await tester.startGesture(
        const Offset(5, 300),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(200, 0));
      await gesture.moveBy(const Offset(200, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('page'), findsOneWidget);

      // A pop fades the page out over the page below, which stays put.
      _navigatorKey.currentState!.pop();
      await tester.pump();
      // Half the 250 ms in, most of the way out.
      await _frames(tester, 8);
      expect(_opacityAbove(tester, 'page'), inExclusiveRange(0.1, 0.3));
      expect(tester.getTopLeft(find.byType(Scaffold).last).dx, 0);
      expect(tester.getTopLeft(find.byType(Scaffold).first).dx, 0);
      await _frames(tester, 8);
      await tester.pump();
      expect(find.text('page'), findsNothing);
    });
  }

  testWidgets('Mornye Android push uses the Cupertino transition', (
    tester,
  ) async {
    await _pumpApp(tester, mornye.copyWith(platform: TargetPlatform.android));
    _push('page');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.ancestor(
        of: find.text('page'),
        matching: find.byType(CupertinoPageTransition),
      ),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
  });

  for (final style in ['Material', 'Mornye']) {
    testWidgets('$style Android back closes a sheet before the page', (
      tester,
    ) async {
      final theme = style == 'Material' ? material : mornye;
      await _pumpApp(tester, theme.copyWith(platform: TargetPlatform.android));
      _push('page');
      await tester.pumpAndSettle();
      showModalBottomSheet<void>(
        context: _navigatorKey.currentContext!,
        builder: (_) => const SizedBox(height: 200, child: Text('sheet')),
      );
      await tester.pumpAndSettle();

      // A predictive back gesture from the system, then its commit.
      const codec = StandardMethodCodec();
      Future<void> send(String method, [Object? arguments]) =>
          tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            SystemChannels.backGesture.name,
            codec.encodeMethodCall(MethodCall(method, arguments)),
            (_) {},
          );
      await send('startBackGesture', <String, Object?>{
        'touchOffset': <double>[5, 300],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      await send('commitBackGesture');
      await tester.pumpAndSettle();

      expect(find.text('sheet'), findsNothing);
      expect(find.text('page'), findsOneWidget);
    });
  }

  group('Material Android back swipe', () {
    const codec = StandardMethodCodec();
    Future<void> swipe(
      WidgetTester tester,
      String method, [
      double? progress,
    ]) => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.backGesture.name,
      codec.encodeMethodCall(
        MethodCall(
          method,
          progress == null
              ? null
              : <String, Object?>{
                  'touchOffset': <double>[5, 300],
                  'progress': progress,
                  'swipeEdge': 0,
                },
        ),
      ),
      (_) {},
    );

    void observe(Iterable<NavigatorState?> Function() navigators) {
      final observer = PageBackSwipe(navigators);
      WidgetsBinding.instance.addObserver(observer);
      addTearDown(() => WidgetsBinding.instance.removeObserver(observer));
    }

    final android = material.copyWith(platform: TargetPlatform.android);

    test('the card still follows the Material control points', () {
      for (final (source, actual) in [
        (Easing.standard, MaterialPhonePageTransitionsBuilder.drawIn),
        (Curves.easeInCubic, MaterialPhonePageTransitionsBuilder.slideOff),
        (Curves.easeOutCubic, const MotionCubic(Curves.easeOutCubic)),
      ]) {
        final curve = source as Cubic;
        // Evaluate points on the path directly, without an inverse search.
        for (var i = 0; i <= 100; i++) {
          final u = i / 100;
          final v = 1 - u;
          double at(double p, double q) =>
              3 * p * v * v * u + 3 * q * v * u * u + u * u * u;
          expect(
            actual.transform(at(curve.a, curve.c)),
            closeTo(at(curve.b, curve.d), 1e-7),
          );
        }
      }
    });

    testWidgets('an even slow pull keeps moving the card under the finger', (
      tester,
    ) async {
      await _pumpApp(tester, android, size: _phone);
      final nav = _navigatorKey.currentState!;
      observe(() => [nav]);
      _push('page');
      await tester.pumpAndSettle();

      await swipe(tester, 'startBackGesture', 0);
      final card = find.byType(Scaffold).last;
      final full = tester.getRect(card);
      final widths = <double>[];
      final steps = <double>[];
      var from = full.left;
      for (var i = 1; i <= 120; i++) {
        await swipe(tester, 'updateBackGestureProgress', i / 120);
        await tester.pump(const Duration(microseconds: 8333));
        final frame = tester.getRect(card);
        widths.add(frame.width);
        steps.add(frame.left - from);
        from = frame.left;
      }
      await swipe(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(tester.getRect(card), full);

      // An even pull draws the card in evenly. It must not hold still for
      // one sample, then jump past the next one to catch up.
      final shrink = (full.width - widths.last) / widths.length;
      expect(shrink, greaterThan(0));
      for (var i = 0; i < widths.length; i++) {
        expect(steps[i], greaterThan(0), reason: 'step $i');
        expect(widths[i], closeTo(full.width - (i + 1) * shrink, .001));
      }
      // The trailing slide changes very little through mid-gesture.
      for (var i = 31; i < 45; i++) {
        expect(steps[i], closeTo(steps[i - 1], .01), reason: 'step $i');
      }
    });

    for (final change in ['an editor', 'a local history entry']) {
      testWidgets('$change opened during Back keeps the page', (tester) async {
        await _pumpApp(tester, android, size: _phone);
        final nav = _navigatorKey.currentState!;
        observe(() => [nav]);
        final allowed = ValueNotifier(true);
        addTearDown(allowed.dispose);
        final route = SteadyPageRoute<void>(
          builder: (_) => ValueListenableBuilder(
            valueListenable: allowed,
            builder: (_, canPop, child) =>
                PopScope(canPop: canPop, child: const Text('page')),
          ),
        );
        nav.push(route);
        await tester.pumpAndSettle();
        await swipe(tester, 'startBackGesture', 0);
        await swipe(tester, 'updateBackGestureProgress', .5);
        await tester.pump();
        expect(nav.userGestureInProgress, isTrue);
        expect(route.animation!.value, lessThan(1));
        final entry = LocalHistoryEntry();
        if (change == 'an editor') {
          allowed.value = false;
        } else {
          route.addLocalHistoryEntry(entry);
        }
        await tester.pump();
        await swipe(tester, 'commitBackGesture');
        await tester.pumpAndSettle();
        expect(nav.userGestureInProgress, isFalse);
        expect(find.text('page'), findsOneWidget);
        expect(route.animation!.value, 1);
        expect(route.willHandlePopInternally, change != 'an editor');
        entry.remove();
        allowed.value = true;
        await tester.pumpAndSettle();
        await swipe(tester, 'startBackGesture', 0);
        await swipe(tester, 'commitBackGesture');
        await tester.pumpAndSettle();
        expect(find.text('home'), findsOneWidget);
      });
    }

    testWidgets('removal during a cancelled swipe releases the navigator', (
      tester,
    ) async {
      await _pumpApp(tester, android, size: _phone);
      observe(() => [_navigatorKey.currentState]);
      _push('page');
      await tester.pumpAndSettle();
      final nav = _navigatorKey.currentState!;
      final page = ModalRoute.of(tester.element(find.text('page')))!;
      await swipe(tester, 'startBackGesture', 0);
      await swipe(tester, 'updateBackGestureProgress', .5);
      await tester.pump();
      await swipe(tester, 'cancelBackGesture');
      await tester.pump();
      expect(page.animation!.value, lessThan(1));
      nav.removeRoute(page);
      await tester.pumpAndSettle();
      expect(nav.userGestureInProgress, isFalse);
      expect(find.text('home'), findsOneWidget);
    });

    for (final finish in ['commitBackGesture', 'cancelBackGesture']) {
      testWidgets('a page removed before $finish releases the navigator', (
        tester,
      ) async {
        await _pumpApp(tester, android, size: _phone);
        observe(() => [_navigatorKey.currentState]);
        _push('page');
        await tester.pumpAndSettle();
        final nav = _navigatorKey.currentState!;
        final page = ModalRoute.of(tester.element(find.text('page')))!;
        await swipe(tester, 'startBackGesture', 0);
        await swipe(tester, 'updateBackGestureProgress', .5);
        await tester.pump();
        expect(nav.userGestureInProgress, isTrue);
        nav.removeRoute(page);
        await tester.pumpAndSettle();
        expect(nav.userGestureInProgress, isFalse);
        _push('replacement');
        await tester.pumpAndSettle();
        await swipe(tester, finish);
        await tester.pumpAndSettle();
        expect(nav.userGestureInProgress, isFalse);
        expect(find.text('replacement'), findsOneWidget);
        await swipe(tester, 'startBackGesture', 0);
        await swipe(tester, 'commitBackGesture');
        await tester.pumpAndSettle();
        expect(find.text('home'), findsOneWidget);
      });

      testWidgets('a page covered during $finish returns at full size', (
        tester,
      ) async {
        await _pumpApp(tester, android, size: _phone);
        observe(() => [_navigatorKey.currentState]);
        _push('page');
        await tester.pumpAndSettle();
        final nav = _navigatorKey.currentState!;
        final page = ModalRoute.of(tester.element(find.text('page')))!;
        await swipe(tester, 'startBackGesture', 0);
        await swipe(tester, 'updateBackGestureProgress', .5);
        await tester.pump();
        expect(page.animation!.value, lessThan(1));
        showDialog<void>(
          context: nav.context,
          builder: (_) => const AlertDialog(title: Text('new dialog')),
        );
        await tester.pumpAndSettle();
        await swipe(tester, finish);
        await tester.pumpAndSettle();
        expect(nav.userGestureInProgress, isFalse);
        expect(find.text('new dialog'), findsOneWidget);
        nav.pop();
        await tester.pumpAndSettle();
        expect(page.animation!.value, 1);
        expect(find.text('page'), findsOneWidget);
      });
    }

    testWidgets('the page follows the finger as a card', (tester) async {
      await _pumpApp(tester, android, size: _phone);
      observe(() => [_navigatorKey.currentState]);
      final width = tester.getSize(find.byType(Scaffold)).width;
      _push('page');
      await tester.pumpAndSettle();

      await swipe(tester, 'startBackGesture', 0);
      await swipe(tester, 'updateBackGestureProgress', 0.5);
      await tester.pump();
      final half = tester.getRect(find.byType(Scaffold).last);
      await swipe(tester, 'updateBackGestureProgress', 1);
      await tester.pump();
      final full = tester.getRect(find.byType(Scaffold).last);
      // Drawn in evenly under the finger, solid, over the page below.
      expect(
        width - half.width,
        moreOrLessEquals((width - full.width) / 2, epsilon: 1),
      );
      expect(full.width, inExclusiveRange(width * 0.88, width * 0.93));
      expect(_opacityAbove(tester, 'page'), 1);
      expect(find.text('home'), findsOneWidget);

      // Let go without going back: the page returns the way it came.
      await swipe(tester, 'cancelBackGesture');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final returning = tester.getRect(find.byType(Scaffold).last);
      expect(returning.width, inExclusiveRange(full.width, width));
      expect(_opacityAbove(tester, 'page'), 1);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(Scaffold).last).width, width);
      expect(find.text('page'), findsOneWidget);

      // Let go to go back: the card leaves from where the finger left it.
      await swipe(tester, 'startBackGesture', 0);
      await swipe(tester, 'updateBackGestureProgress', 1);
      await tester.pump();
      await swipe(tester, 'commitBackGesture');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final leaving = tester.getRect(find.byType(Scaffold).last);
      expect(leaving.width, lessThan(full.width));
      expect(leaving.width, greaterThan(full.width - 20));
      expect(leaving.left, greaterThan(full.left));
      await tester.pumpAndSettle();
      expect(find.text('page'), findsNothing);
      expect(tester.getRect(find.byType(Scaffold)).width, width);
    });

    testWidgets('reduced motion keeps a predictive drag under the finger', (
      tester,
    ) async {
      await _pumpApp(tester, android, reducedMotion: true, size: _phone);
      final nav = _navigatorKey.currentState!;
      observe(() => [nav]);
      _push('page');
      await tester.pumpAndSettle();
      for (final finish in ['cancelBackGesture', 'commitBackGesture']) {
        await swipe(tester, 'startBackGesture', 0);
        await swipe(tester, 'updateBackGestureProgress', .5);
        await tester.pump();
        final half = tester.getRect(find.byType(Scaffold).last);
        expect(half.width, lessThan(_phone.width));
        await swipe(tester, 'updateBackGestureProgress', 1);
        await tester.pump();
        final full = tester.getRect(find.byType(Scaffold).last);
        expect(full.width, lessThan(half.width));
        await swipe(tester, finish);
        await tester.pumpAndSettle();
        expect(nav.userGestureInProgress, isFalse);
        expect(
          find.text('page'),
          finish == 'cancelBackGesture' ? findsOneWidget : findsNothing,
        );
      }
    });

    testWidgets('a cover flies back to its row on a swipe as on a press', (
      tester,
    ) async {
      const row = Key('row-cover');
      const header = Key('header-cover');
      Widget cover(BuildContext context, Key key, double size) => Hero(
        tag: 'cover',
        transitionOnUserGestures: heroFollowsBackSwipe(context),
        child: SizedBox.square(
          key: key,
          dimension: size,
          child: const ColoredBox(color: Colors.red),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: _navigatorKey,
          theme: android,
          home: Scaffold(
            body: Builder(
              builder: (context) => Align(
                alignment: Alignment.topLeft,
                child: cover(context, row, 40),
              ),
            ),
          ),
        ),
      );
      observe(() => [_navigatorKey.currentState]);
      final rowRect = tester.getRect(find.byKey(row));
      Future<void> open() async {
        _navigatorKey.currentState!.push(
          SteadyPageRoute<void>(
            builder: (context) =>
                Scaffold(body: Center(child: cover(context, header, 200))),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open();
      final headerRect = tester.getRect(find.byKey(header));

      // Under the finger the cover has left the page and is on its way.
      await swipe(tester, 'startBackGesture', 0);
      await swipe(tester, 'updateBackGestureProgress', 1);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(header), findsNothing);
      final flying = tester.getRect(find.byKey(row));
      expect(flying.width, inExclusiveRange(rowRect.width, headerRect.width));
      expect(flying.center.dx, lessThan(headerRect.center.dx));

      // Let go without going back: the cover returns to the page.
      await swipe(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(header)), headerRect);

      // Let go to go back: it lands on its row.
      await swipe(tester, 'startBackGesture', 0);
      await swipe(tester, 'updateBackGestureProgress', 1);
      await tester.pump();
      await swipe(tester, 'commitBackGesture');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(header), findsNothing);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(row)), rowRect);

      // A press flies it the same way.
      await open();
      _navigatorKey.currentState!.pop();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(header), findsNothing);
      expect(
        tester.getRect(find.byKey(row)).width,
        inExclusiveRange(rowRect.width, headerRect.width),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(row)), rowRect);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a dialog above the page closes first', (tester) async {
      await _pumpApp(tester, android);
      observe(() => [_navigatorKey.currentState]);
      final width = tester.getSize(find.byType(Scaffold)).width;
      _push('page');
      await tester.pumpAndSettle();
      showDialog<void>(
        context: _navigatorKey.currentContext!,
        builder: (_) => const AlertDialog(content: Text('dialog')),
      );
      await tester.pumpAndSettle();

      await swipe(tester, 'startBackGesture', 0);
      await swipe(tester, 'updateBackGestureProgress', 1);
      await tester.pump();
      expect(tester.getRect(find.byType(Scaffold).last).width, width);
      await swipe(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('dialog'), findsNothing);
      expect(find.text('page'), findsOneWidget);
    });

    testWidgets('the swipe reaches the navigator a back press would', (
      tester,
    ) async {
      final tab = GlobalKey<NavigatorState>();
      Route<void> page(String label) =>
          MaterialPageRoute<void>(builder: (_) => Scaffold(body: Text(label)));
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: _navigatorKey,
          theme: android,
          home: Navigator(key: tab, onGenerateRoute: (_) => page('tab')),
        ),
      );
      observe(() => [_navigatorKey.currentState, tab.currentState]);
      Future<void> swipeBack() async {
        await swipe(tester, 'startBackGesture', 0);
        await swipe(tester, 'updateBackGestureProgress', 1);
        await tester.pump();
        await swipe(tester, 'commitBackGesture');
        await tester.pumpAndSettle();
      }

      // A root page above a page of the tab: only the root page goes.
      tab.currentState!.push(page('tab page'));
      await tester.pumpAndSettle();
      _navigatorKey.currentState!.push(page('root page'));
      await tester.pumpAndSettle();
      await swipeBack();
      expect(find.text('root page'), findsNothing);
      expect(find.text('tab page'), findsOneWidget);

      // Nothing above the tab at the root: its page goes.
      await swipeBack();
      expect(find.text('tab page'), findsNothing);
      expect(find.text('tab'), findsOneWidget);
    });
  });

  group('reduced motion', () {
    for (final (style, theme, platform) in [
      ('Material', material, TargetPlatform.windows),
      ('Material', material, TargetPlatform.android),
      ('Mornye', mornye, TargetPlatform.macOS),
      ('Mornye', mornye, TargetPlatform.iOS),
    ]) {
      testWidgets('$style ${platform.name} pushes and pops at once', (
        tester,
      ) async {
        await _pumpApp(
          tester,
          theme.copyWith(platform: platform),
          reducedMotion: true,
        );
        _push('page');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getTopLeft(find.byType(Scaffold).last), Offset.zero);
        expect(_opacityAbove(tester, 'page'), 1);
        await tester.pumpAndSettle();

        _navigatorKey.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text('page'), findsNothing);
        expect(find.text('home'), findsOneWidget);
        await tester.pumpAndSettle();
      });
    }

    testWidgets('Mornye iOS back swipe still follows the finger', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        mornye.copyWith(platform: TargetPlatform.iOS),
        reducedMotion: true,
      );
      _push('page');
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(const Offset(5, 300));
      await gesture.moveBy(const Offset(20, 0));
      await gesture.moveBy(const Offset(180, 0));
      await tester.pump();
      expect(
        tester.getTopLeft(find.byType(Scaffold).last).dx,
        greaterThan(100),
      );
      await gesture.moveBy(const Offset(300, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('page'), findsNothing);
    });
  });
}
