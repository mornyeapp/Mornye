import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/material_card_route.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/adaptive_layout.dart' show AdaptiveUiScaler;

final _navigator = GlobalKey<NavigatorState>();
const _page = ValueKey('page');
const _phone = Size(412, 915);

/// Builds of the opened page, to show the growth does not rebuild it.
var _pageBuilds = 0;

/// A grid of cards that open their page through [pushCardPage].
Future<void> _pump(
  WidgetTester tester, {
  Size size = _phone,
  bool mornye = false,
  bool reducedMotion = false,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  double scrolled = 0,
  double interfaceSize = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _pageBuilds = 0;
  final theme = mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: _navigator,
      theme: theme.copyWith(platform: TargetPlatform.android),
      // The Interface size setting lays the app out in a scaled window.
      builder: (context, child) => AdaptiveUiScaler(
        userScale: interfaceSize,
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: MaterialMotionScope(tier: tier, child: child!),
          ),
        ),
      ),
      home: Scaffold(
        body: GridView.count(
          controller: ScrollController(initialScrollOffset: scrolled),
          crossAxisCount: 2,
          padding: const EdgeInsets.all(16),
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          children: [
            for (var index = 0; index < 12; index++)
              MornyeZoomSource(
                radius: 16,
                child: Builder(
                  builder: (context) => GestureDetector(
                    onTap: () => pushCardPage<void>(
                      context,
                      (_) => Builder(
                        builder: (context) {
                          _pageBuilds++;
                          return Scaffold(
                            key: _page,
                            body: Center(child: Text('album $index')),
                          );
                        },
                      ),
                    ),
                    child: ColoredBox(
                      color: Colors.teal,
                      child: Center(child: Text('card $index')),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

Route<dynamic>? _top() {
  Route<dynamic>? top;
  _navigator.currentState!.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

Rect _pageRect(WidgetTester tester) => tester.getRect(find.byKey(_page));

double _pageOpacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find.ancestor(of: find.byKey(_page), matching: find.byType(Opacity)),
    )
    .opacity;

Future<void> _frames(WidgetTester tester, int count) async {
  for (var frame = 0; frame < count; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _gesture(WidgetTester tester, String method, [double? progress]) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.backGesture.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(
          method,
          progress == null
              ? null
              : <String, Object?>{
                  'touchOffset': <double>[5, 400],
                  'progress': progress,
                  'swipeEdge': 0,
                },
        ),
      ),
      (_) {},
    );

void _observeBackSwipe() {
  final observer = PageBackSwipe(() => [_navigator.currentState]);
  WidgetsBinding.instance.addObserver(observer);
  addTearDown(() => WidgetsBinding.instance.removeObserver(observer));
}

void main() {
  setUp(() => MotionPace.speed = 1);
  tearDown(() => MotionPace.speed = 1);

  testWidgets('a Material phone page grows out of the tapped card', (
    tester,
  ) async {
    await _pump(tester);
    final card = tester.getRect(find.byType(MornyeZoomSource).at(1));
    await tester.tap(find.text('card 1'));
    await tester.pump();
    expect(_top(), isA<MaterialCardPageRoute<void>>());
    // The first frame lays the page out offstage, for heroes.
    await tester.pump();

    // It starts as the card: its outline and width, its top on the card's.
    final start = _pageRect(tester);
    expect(start.left, moreOrLessEquals(card.left, epsilon: 0.5));
    expect(start.top, moreOrLessEquals(card.top, epsilon: 0.5));
    expect(start.width, moreOrLessEquals(card.width, epsilon: 0.5));
    expect(_pageOpacity(tester), lessThan(0.2));
    // Scaling the clipped card should not filter a full screen each tick.
    final transforms = find.ancestor(
      of: find.byKey(_page),
      matching: find.byType(Transform),
    );
    expect(
      tester
          .widgetList<Transform>(transforms)
          .where((transform) => transform.filterQuality != null),
      isEmpty,
    );

    // Then it grows every frame, solid within the first third.
    var width = start.width;
    var solidAt = -1;
    for (var frame = 0; frame < 40; frame++) {
      await _frames(tester, 1);
      final now = _pageRect(tester).width;
      expect(now, greaterThanOrEqualTo(width - 0.01));
      width = now;
      if (solidAt < 0 && _pageOpacity(tester) == 1) solidAt = frame;
    }
    expect(solidAt, inInclusiveRange(1, 10));
    await tester.pumpAndSettle();
    expect(_pageRect(tester), Offset.zero & _phone);
    expect(tester.binding.hasScheduledFrame, isFalse);
    // The page was built for its first frame, not for every frame after.
    expect(_pageBuilds, lessThanOrEqualTo(2));
  });

  testWidgets('Back shrinks it onto the card, which shows in the end', (
    tester,
  ) async {
    await _pump(tester);
    final card = tester.getRect(find.byType(MornyeZoomSource).at(2));
    await tester.tap(find.text('card 2'));
    await tester.pumpAndSettle();

    _navigator.currentState!.pop();
    await tester.pump();
    var width = _pageRect(tester).width;
    var lastOpacity = 1.0;
    while (find.byKey(_page).evaluate().isNotEmpty) {
      final rect = _pageRect(tester);
      expect(rect.width, lessThanOrEqualTo(width + 0.01));
      width = rect.width;
      lastOpacity = _pageOpacity(tester);
      await _frames(tester, 1);
    }
    // Its last frames were the card's size and faded to the card itself.
    expect(width, lessThan(card.width * 1.2));
    expect(lastOpacity, lessThan(0.5));
    expect(find.text('card 2'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final hz in [60, 120]) {
    testWidgets('the cover arriving a tick late keeps the opening at $hz Hz', (
      tester,
    ) async {
      await _pump(tester);
      tester.view.display.refreshRate = hz.toDouble();
      addTearDown(tester.view.display.resetRefreshRate);
      final tick = SteadyStartTicks.frameForRate(hz.toDouble());
      Future<double> firstMove(int ticks) async {
        await tester.tap(find.text('card 6'));
        await tester.pump();
        final ready = Completer<void>();
        (_top()! as MaterialCardPageRoute<void>).holdStart(ready.future);
        await tester.pump();
        final start = _pageRect(tester);
        await tester.pump(tick);
        expect(_pageRect(tester), start);
        ready.complete();
        await tester.idle();
        await tester.pump(tick * ticks);
        final delta = start.top - _pageRect(tester).top;
        await tester.pumpAndSettle(tick);
        _navigator.currentState!.pop();
        await tester.pumpAndSettle(tick);
        return delta;
      }

      final regular = await firstMove(1);
      final delayed = await firstMove(2);
      expect(regular, greaterThan(0));
      expect(delayed, moreOrLessEquals(regular, epsilon: 0.01));
    });
  }

  testWidgets('the opening keeps its stride across a missed frame at 120 Hz', (
    tester,
  ) async {
    await _pump(tester);
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    await tester.tap(find.text('card 6'));
    await tester.pump();
    await tester.pump();
    const tick = Duration(microseconds: 8333);
    for (var i = 0; i < 7; i++) {
      await tester.pump(tick);
    }
    final before = _pageRect(tester).top;
    await tester.pump(tick);
    final start = _pageRect(tester);
    final stride = before - start.top;
    expect(stride, greaterThan(0));
    await tester.pump(tick * 4);
    final interrupted = _pageRect(tester);
    expect(start.top - interrupted.top, inExclusiveRange(0, 2 * stride));
    _navigator.currentState!.pop();
    await tester.pump();
    expect(_pageRect(tester), interrupted);
    await tester.pumpAndSettle(tick);
    expect(find.byKey(_page), findsNothing);
  });

  testWidgets('a cold card stays in reach across a long foreground hitch', (
    tester,
  ) async {
    await _pump(tester);
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    await tester.tap(find.text('card 6'));
    await tester.pump();
    await tester.pump();
    // Replay the first Lyrics visit at 120 Hz on a regular Material card.
    // The longest gap came as the card approached its fastest motion.
    for (final us in [16667, 33333, 58334, 33333]) {
      await tester.pump(Duration(microseconds: us));
    }
    final before = _pageRect(tester).top;
    const tick = Duration(microseconds: 8333);
    await tester.pump(tick);
    final start = _pageRect(tester).top;
    final stride = before - start;
    expect(stride, greaterThan(0));
    await tester.pump(const Duration(microseconds: 116673));
    final interrupted = _pageRect(tester);
    expect(start - interrupted.top, inExclusiveRange(0, 2 * stride));
    _navigator.currentState!.pop();
    await tester.pump();
    expect(_pageRect(tester), interrupted);
    await tester.pumpAndSettle(tick);
    expect(find.byKey(_page), findsNothing);
  });

  testWidgets('Back during the opening keeps the current size and opacity', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('card 2'));
    await tester.pump();
    await _frames(tester, 3);
    final opening = _pageRect(tester);
    final opacity = _pageOpacity(tester);
    expect(opacity, inExclusiveRange(0, 1));

    _navigator.currentState!.pop();
    await tester.pump();
    expect(_pageRect(tester), opening);
    expect(_pageOpacity(tester), closeTo(opacity, 0.001));
    await _frames(tester, 1);
    expect(_pageOpacity(tester), lessThan(opacity));
    await tester.pumpAndSettle();
  });

  testWidgets('Back lands on a low tile without an invisible tail at 120 Hz', (
    tester,
  ) async {
    await _pump(tester);
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    const tick = Duration(microseconds: 8333);
    final tile = tester.getRect(find.byType(MornyeZoomSource).at(6));
    await tester.tap(find.text('card 6'));
    await tester.pumpAndSettle(tick);
    _navigator.currentState!.pop();
    await tester.pump();
    var invisibleFrames = 0;
    var lastTop = 0.0;
    while (find.byKey(_page).evaluate().isNotEmpty) {
      if ((_pageOpacity(tester) * 255).round() > 0) {
        lastTop = _pageRect(tester).top;
      } else {
        invisibleFrames++;
      }
      await tester.pump(tick);
    }
    expect(lastTop, closeTo(tile.top, 2));
    expect(invisibleFrames, 0);
    await tester.tap(find.text('card 1'));
    await tester.pumpAndSettle();
    expect(find.text('album 1'), findsOneWidget);
  });

  testWidgets('a slow predictive pull never sticks on an album card', (
    tester,
  ) async {
    _observeBackSwipe();
    await _pump(tester);
    await tester.tap(find.text('card 0'));
    await tester.pumpAndSettle();
    final full = _pageRect(tester);
    await _gesture(tester, 'startBackGesture', 0);
    final frames = <Rect>[];
    for (var i = 1; i <= 120; i++) {
      await _gesture(tester, 'updateBackGestureProgress', i / 120);
      await tester.pump(const Duration(microseconds: 8333));
      frames.add(_pageRect(tester));
    }
    await _gesture(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(_pageRect(tester), full);

    final shrink = (full.width - frames.last.width) / frames.length;
    expect(shrink, greaterThan(0));
    for (var i = 1; i < frames.length; i++) {
      final now = frames[i];
      final before = frames[i - 1];
      expect(now.left, greaterThan(before.left), reason: 'step $i');
      expect(before.width - now.width, closeTo(shrink, .001));
    }
  });

  testWidgets('Back during a cancelled swipe leaves from the returning page', (
    tester,
  ) async {
    _observeBackSwipe();
    await _pump(tester);
    await tester.tap(find.text('card 0'));
    await tester.pumpAndSettle();
    await _gesture(tester, 'startBackGesture', 0);
    await _gesture(tester, 'updateBackGestureProgress', 0.8);
    await tester.pump();
    final held = _pageRect(tester);
    await _gesture(tester, 'cancelBackGesture');
    await tester.pump();
    await _frames(tester, 6);
    final returning = _pageRect(tester);
    expect(returning.width, greaterThan(held.width));

    _navigator.currentState!.pop();
    await tester.pump();
    expect(_pageRect(tester), returning);
    await _frames(tester, 1);
    expect(_pageRect(tester).width, lessThan(returning.width));
    await tester.pumpAndSettle();
    expect(find.text('card 0'), findsOneWidget);
  });

  testWidgets('a late swipe cancellation cannot reopen a popped page', (
    tester,
  ) async {
    _observeBackSwipe();
    await _pump(tester);
    await tester.tap(find.text('card 0'));
    await tester.pumpAndSettle();
    await _gesture(tester, 'startBackGesture', 0);
    await _gesture(tester, 'updateBackGestureProgress', 0.6);
    await tester.pump();
    _navigator.currentState!.pop();
    await tester.pump();
    await _gesture(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(find.byKey(_page), findsNothing);
    expect(_navigator.currentState!.userGestureInProgress, isFalse);
  });

  testWidgets('the back swipe draws it in as a card, then into its card', (
    tester,
  ) async {
    _observeBackSwipe();
    await _pump(tester);
    final card = tester.getRect(find.byType(MornyeZoomSource).at(0));
    await tester.tap(find.text('card 0'));
    await tester.pumpAndSettle();

    await _gesture(tester, 'startBackGesture', 0);
    await _gesture(tester, 'updateBackGestureProgress', 0.6);
    await tester.pump();
    // Under the finger it is the usual leaving card: drawn in, still wide.
    final held = _pageRect(tester);
    expect(held.width, inExclusiveRange(_phone.width * 0.85, _phone.width));
    expect(_pageOpacity(tester), 1);

    // Let go short: it comes back whole.
    await _gesture(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(_pageRect(tester), Offset.zero & _phone);

    // Committed: from under the finger into the card it came from.
    await _gesture(tester, 'startBackGesture', 0);
    await _gesture(tester, 'updateBackGestureProgress', 0.6);
    await tester.pump();
    await _gesture(tester, 'commitBackGesture');
    await tester.pump();
    Rect? last;
    while (find.byKey(_page).evaluate().isNotEmpty) {
      last = _pageRect(tester);
      await _frames(tester, 1);
    }
    expect(last!.center.dx, lessThan(card.right + 40));
    expect(last.width, lessThan(_phone.width / 2));
  });

  for (final interfaceSize in [0.8, 1.3]) {
    testWidgets('at interface size $interfaceSize it grows from its card and '
        'lands back on it', (tester) async {
      await _pump(tester, interfaceSize: interfaceSize);
      // Both rects in window pixels, whatever the app's own scale.
      final card = tester.getRect(find.byType(MornyeZoomSource).at(1));
      await tester.tap(find.text('card 1'));
      await tester.pump();
      expect(_top(), isA<MaterialCardPageRoute<void>>());
      await tester.pump();
      final start = _pageRect(tester);
      expect(start.left, moreOrLessEquals(card.left, epsilon: 0.5));
      expect(start.top, moreOrLessEquals(card.top, epsilon: 0.5));
      expect(start.width, moreOrLessEquals(card.width, epsilon: 0.5));
      await tester.pumpAndSettle();
      expect(_pageRect(tester), Offset.zero & _phone);

      _navigator.currentState!.pop();
      await tester.pump();
      Rect? last;
      while (find.byKey(_page).evaluate().isNotEmpty) {
        last = _pageRect(tester);
        await _frames(tester, 1);
      }
      expect(last!.center.dx, moreOrLessEquals(card.center.dx, epsilon: 8));
      expect(last.width, lessThan(card.width * 1.2));
    });
  }

  testWidgets('a card mostly scrolled away opens the usual way', (
    tester,
  ) async {
    await _pump(tester, scrolled: 120);
    // The first row's cards sit mostly above the top now.
    final card = tester.getRect(find.byType(MornyeZoomSource).at(0));
    expect(card.top, lessThan(-card.height / 2));
    // A card in sight below it still grows.
    await tester.tap(find.text('card 2'));
    await tester.pump();
    expect(_top(), isA<MaterialCardPageRoute<void>>());
    await tester.pumpAndSettle();
    _navigator.currentState!.pop();
    await tester.pumpAndSettle();

    final hidden = find.text('card 0');
    await tester.tapAt(
      tester.getRect(find.byType(MornyeZoomSource).at(0)).bottomCenter -
          const Offset(0, 4),
    );
    await tester.pump();
    expect(hidden, findsOneWidget);
    expect(_top(), isA<SteadyPageRoute<void>>());
    await tester.pumpAndSettle();
  });

  testWidgets('a low budget keeps the card page full size through Back', (
    tester,
  ) async {
    _observeBackSwipe();
    await _pump(tester, tier: MaterialMotionTier.low);
    await tester.tap(find.text('card 1'));
    await tester.pump();
    expect(_top(), isA<SteadyPageRoute<void>>());
    await _frames(tester, 4);
    expect(_pageRect(tester).size, _phone);
    await tester.pumpAndSettle();

    for (final finish in ['cancelBackGesture', 'commitBackGesture']) {
      await _gesture(tester, 'startBackGesture', 0);
      await _gesture(tester, 'updateBackGestureProgress', 0.65);
      await tester.pump();
      expect(_pageRect(tester).size, _phone);
      expect(_pageRect(tester).left, greaterThan(0));
      await _gesture(tester, finish);
      await tester.pumpAndSettle();
      if (finish == 'cancelBackGesture') {
        expect(_pageRect(tester), Offset.zero & _phone);
      }
    }
    expect(find.byKey(_page), findsNothing);
    expect(_navigator.currentState!.userGestureInProgress, isFalse);
  });

  testWidgets('reduced motion opens and closes it at once', (tester) async {
    await _pump(tester, reducedMotion: true);
    await tester.tap(find.text('card 1'));
    await tester.pump();
    await tester.pump();
    expect(_pageRect(tester), Offset.zero & _phone);
    expect(tester.binding.hasScheduledFrame, isFalse);
    _navigator.currentState!.pop();
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_page), findsNothing);
  });

  testWidgets('the growth follows the animation speed', (tester) async {
    Future<int> framesToGrow() async {
      await _pump(tester);
      await tester.tap(find.text('card 1'));
      await tester.pump();
      await tester.pump();
      var frames = 0;
      while (_pageRect(tester).width < _phone.width - 1) {
        await _frames(tester, 1);
        frames++;
      }
      await tester.pumpAndSettle();
      _navigator.currentState!.pop();
      await tester.pumpAndSettle();
      return frames;
    }

    final normal = await framesToGrow();
    MotionPace.speed = 0.5;
    final slow = await framesToGrow();
    expect(slow, closeTo(normal * 2, 3));
  });

  for (final (label, size, mornye) in [
    ('a Material tablet', const Size(1000, 1300), false),
    ('Mornye', _phone, true),
  ]) {
    testWidgets('$label keeps its own way in', (tester) async {
      await _pump(tester, size: size, mornye: mornye);
      await tester.tap(find.text('card 1'));
      await tester.pump();
      expect(
        _top(),
        mornye
            ? isA<MornyeZoomPageRoute<void>>()
            : isA<SteadyPageRoute<void>>(),
      );
      await tester.pumpAndSettle();
    });
  }
}
