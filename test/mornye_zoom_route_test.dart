import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/card_entrance.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';

final _navigatorKey = GlobalKey<NavigatorState>();
const _cardKey = Key('card');
const _plainKey = Key('plain');
const _pageKey = Key('page');

const _screen = Size(400, 800);
const _card = Rect.fromLTWH(20, 200, 160, 200);

Future<void> _pumpApp(
  WidgetTester tester, {
  ThemeData? theme,
  bool reducedMotion = false,
  TextDirection direction = TextDirection.ltr,
  Widget page = const Text('page'),
}) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  Widget open(Key key) => Builder(
    builder: (context) => GestureDetector(
      key: key,
      onTap: () => pushCardPage<void>(
        context,
        (_) => Scaffold(
          body: SizedBox.expand(key: _pageKey, child: page),
        ),
      ),
      child: const ColoredBox(color: Color(0xFF2050C0)),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: _navigatorKey,
      theme: (theme ?? MornyeTheme.build(Brightness.light)).copyWith(
        platform: TargetPlatform.iOS,
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
        child: Directionality(textDirection: direction, child: child!),
      ),
      home: Scaffold(
        body: Stack(
          children: [
            Positioned.fromRect(
              rect: _card,
              child: MornyeZoomSource(radius: 12, child: open(_cardKey)),
            ),
            Positioned(
              left: 220,
              top: 200,
              width: 160,
              height: 200,
              child: open(_plainKey),
            ),
          ],
        ),
      ),
    ),
  );
}

ModalRoute<dynamic> _pageRoute(WidgetTester tester) =>
    ModalRoute.of(tester.element(find.byKey(_pageKey)))!;

Rect _page(WidgetTester tester) => tester.getRect(find.byKey(_pageKey));

double _opacity(WidgetTester tester) => tester
    .widgetList<Opacity>(
      find.ancestor(of: find.byKey(_pageKey), matching: find.byType(Opacity)),
    )
    .fold(1.0, (opacity, widget) => opacity * widget.opacity);

/// Frames that come on time: a longer step reads as a late frame.
Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// The page at the card's width with its top on the card's.
Rect get _onCard => Rect.fromLTWH(
  _card.left,
  _card.top,
  _card.width,
  _screen.height * _card.width / _screen.width,
);

void _expectRect(Rect actual, Rect expected, {double epsilon = 0.5}) {
  expect(actual.left, moreOrLessEquals(expected.left, epsilon: epsilon));
  expect(actual.top, moreOrLessEquals(expected.top, epsilon: epsilon));
  expect(actual.width, moreOrLessEquals(expected.width, epsilon: epsilon));
  expect(actual.height, moreOrLessEquals(expected.height, epsilon: epsilon));
}

class _PagePainter extends CustomPainter {
  _PagePainter(this.color, this.onPaint) : super(repaint: color);

  final ValueNotifier<Color> color;
  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) {
    onPaint();
    canvas.drawRect(Offset.zero & size, Paint()..color = color.value);
  }

  @override
  bool shouldRepaint(_PagePainter oldDelegate) => false;
}

void main() {
  testWidgets(
    'an opening zoom releases deferred work once, even after a swipe',
    (tester) async {
      final phases = <bool>[];
      await _pumpApp(
        tester,
        page: Builder(
          builder: (context) {
            phases.add(CardEntrance.openingOf(context));
            return const Text('page');
          },
        ),
      );
      await tester.tap(find.byKey(_cardKey));
      await tester.pump();
      await _frames(tester, 5);
      expect(phases, [true]);
      await tester.pumpAndSettle();
      expect(phases, [true, false]);
      final route = _pageRoute(tester) as MornyeZoomPageRoute<void>;
      route.handleStartBackGesture(progress: 0.6);
      await tester.pump();
      route.handleCancelBackGesture();
      await tester.pumpAndSettle();
      _navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(phases, [true, false]);
    },
  );

  for (final hz in [60, 120]) {
    testWidgets('an interrupted zoom keeps its stride at $hz Hz', (
      tester,
    ) async {
      await _pumpApp(tester);
      tester.view.display.refreshRate = hz.toDouble();
      addTearDown(tester.view.display.resetRefreshRate);
      final tick = Duration(microseconds: (1e6 / hz).round());
      await tester.tap(find.byKey(_cardKey));
      await tester.pump();
      await tester.pump();
      for (var i = 0; i < hz ~/ 15; i++) {
        await tester.pump(tick);
      }
      final from = _page(tester);
      await tester.pump(tick);
      final before = _page(tester);
      final stride = before.width - from.width;
      expect(stride, greaterThan(0));
      await tester.pump(tick * 4);
      final after = _page(tester);
      expect(after.width - before.width, inExclusiveRange(0, stride * 2));
      _navigatorKey.currentState!.pop();
      await tester.pump();
      _expectRect(_page(tester), after);
      await tester.pumpAndSettle(tick);
      expect(find.byKey(_pageKey), findsNothing);
    });
  }

  testWidgets('Back during the first fade keeps the current opacity', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(_cardKey));
    await tester.pump();
    await _frames(tester, 2);
    final before = _opacity(tester);
    expect(before, inExclusiveRange(0, 1));
    final bounds = _page(tester);
    _navigatorKey.currentState!.pop();
    await tester.pump();
    _expectRect(_page(tester), bounds);
    expect(_opacity(tester), closeTo(before, 0.001));
    await _frames(tester, 1);
    expect(_opacity(tester), lessThan(before));
    await tester.pumpAndSettle();
    expect(find.byKey(_pageKey), findsNothing);
  });

  testWidgets('a tapped card opens its page as a zoom from the card', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(_cardKey));
    await tester.pump();
    // Laid out offstage for its first frame, as every pushed page.
    await tester.pump(const Duration(milliseconds: 16));

    final route = _pageRoute(tester);
    expect(route, isA<MornyeZoomPageRoute<void>>());
    expect((route as MornyeZoomPageRoute<void>).cardRadius, 12);
    // The whole page, scaled to the card's width, starts over the card and
    // fades in.
    final start = route.animation!.value;
    expect(start, lessThan(0.1));
    _expectRect(
      _page(tester),
      Rect.lerp(_onCard, Offset.zero & _screen, start)!,
    );
    expect(_opacity(tester), lessThan(0.3));

    await _frames(tester, 4);
    final value = route.animation!.value;
    expect(value, inExclusiveRange(0.3, 0.7));
    _expectRect(
      _page(tester),
      Rect.lerp(_onCard, Offset.zero & _screen, value)!,
    );
    expect(_opacity(tester), 1);
    // The page below stays where it is, under a light scrim.
    expect(tester.getRect(find.byKey(_cardKey)), _card);

    await tester.pumpAndSettle();
    _expectRect(_page(tester), Offset.zero & _screen, epsilon: 0);
    expect(route.animation!.value, 1);
  });

  testWidgets('zoom reuses the page paint until the page changes', (
    tester,
  ) async {
    var paints = 0;
    final color = ValueNotifier<Color>(Colors.blue);
    addTearDown(color.dispose);
    await _pumpApp(
      tester,
      page: CustomPaint(painter: _PagePainter(color, () => paints++)),
    );
    await tester.tap(find.byKey(_cardKey));
    await tester.pump();
    await _frames(tester, 5);
    final beforeMove = _page(tester);
    final beforePaints = paints;
    expect(beforePaints, greaterThan(0));

    await _frames(tester, 3);
    expect(_page(tester).width, greaterThan(beforeMove.width));
    expect(paints, beforePaints);

    color.value = Colors.green;
    await _frames(tester, 1);
    expect(paints, beforePaints + 1);
    await tester.pumpAndSettle();
  });

  testWidgets('closing shrinks the page back onto its card', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();
    final route = _pageRoute(tester);

    _navigatorKey.currentState!.pop();
    await tester.pump();
    await _frames(tester, 3);
    final closing = _page(tester);
    expect(closing.width, inExclusiveRange(_card.width, _screen.width));
    expect(closing.left, inExclusiveRange(0, _card.left));

    while (route.animation!.value > 0.05) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    _expectRect(
      _page(tester),
      Rect.lerp(_onCard, Offset.zero & _screen, route.animation!.value)!,
    );
    // Gone before the spring's slow last stretch onto the card.
    expect(_opacity(tester), 0);
    await tester.pumpAndSettle();
    expect(find.text('page'), findsNothing);
  });

  testWidgets('Material, a computer and a tap outside a card slide', (
    tester,
  ) async {
    await _pumpApp(tester, theme: AppTheme.light());
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();
    expect(_pageRoute(tester), isA<SteadyPageRoute<void>>());
    _navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();

    await _pumpApp(tester);
    await tester.tap(find.byKey(_plainKey));
    await tester.pumpAndSettle();
    expect(_pageRoute(tester), isA<SteadyPageRoute<void>>());
    _navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();

    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();
    expect(_pageRoute(tester), isA<SteadyPageRoute<void>>());
  });

  testWidgets('reduced motion opens and closes the page at once', (
    tester,
  ) async {
    await _pumpApp(tester, reducedMotion: true);
    await tester.tap(find.byKey(_cardKey));
    await tester.pump();
    expect(_pageRoute(tester), isA<MornyeZoomPageRoute<void>>());
    _expectRect(_page(tester), Offset.zero & _screen, epsilon: 0);
    expect(_opacity(tester), 1);

    _navigatorKey.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('page'), findsNothing);
  });

  testWidgets('a slower animation speed opens the page more slowly', (
    tester,
  ) async {
    addTearDown(() => MotionPace.speed = 1);
    Future<double> openedAfterFiveFrames() async {
      await tester.tap(find.byKey(_cardKey));
      await tester.pump();
      await _frames(tester, 5);
      final value = _pageRoute(tester).animation!.value;
      await tester.pumpAndSettle();
      _navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      return value;
    }

    await _pumpApp(tester);
    final usual = await openedAfterFiveFrames();
    MotionPace.speed = 0.5;
    expect(await openedAfterFiveFrames(), lessThan(usual - 0.1));
  });

  testWidgets('the edge swipe shrinks the page under the finger', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();

    // A short swipe let go puts the page back.
    var gesture = await tester.startGesture(const Offset(5, 400));
    await gesture.moveBy(const Offset(20, 0));
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    final pulled = _page(tester);
    expect(pulled.width, lessThan(_screen.width - 20));
    expect(pulled.right, moreOrLessEquals(_screen.width));
    expect(find.text('page'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    _expectRect(_page(tester), Offset.zero & _screen, epsilon: 0);

    // A long one closes it from where the finger left it.
    gesture = await tester.startGesture(const Offset(5, 400));
    await gesture.moveBy(const Offset(20, 0));
    await gesture.moveBy(const Offset(280, 0));
    await tester.pump();
    final far = _page(tester);
    expect(far.width, lessThan(pulled.width));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(_page(tester).width, lessThanOrEqualTo(far.width));
    await tester.pumpAndSettle();
    expect(find.text('page'), findsNothing);
    expect(_navigatorKey.currentState!.userGestureInProgress, isFalse);
  });

  for (final direction in TextDirection.values) {
    testWidgets(
      'the first accepted edge move follows the finger in $direction',
      (tester) async {
        final rtl = direction == TextDirection.rtl;
        await _pumpApp(
          tester,
          direction: direction,
          page: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: (_) {},
          ),
        );
        await tester.tap(find.byKey(_cardKey));
        await tester.pumpAndSettle();
        final gesture = await tester.startGesture(Offset(rtl ? 395 : 5, 400));
        await gesture.moveBy(Offset(rtl ? -64 : 64, 0));
        await tester.pump();
        final page = _page(tester);
        expect(page.width, closeTo(_screen.width - .4 * 64, .01));
        expect(rtl ? page.left : page.right, closeTo(rtl ? 0 : 400, .01));
        await gesture.up();
        await tester.pumpAndSettle();
        _expectRect(_page(tester), Offset.zero & _screen);
      },
    );
  }

  testWidgets('cancelling a long edge pull cannot close the page', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(const Offset(5, 400));
    await gesture.moveBy(const Offset(24, 0));
    await gesture.moveBy(const Offset(280, 0));
    await tester.pump();
    expect(_page(tester).width, lessThan(320));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(find.byKey(_pageKey), findsOneWidget);
    _expectRect(_page(tester), Offset.zero & _screen);
    expect(_navigatorKey.currentState!.userGestureInProgress, isFalse);
  });

  testWidgets('a second edge touch catches the returning page on contact', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();
    final route = _pageRoute(tester) as MornyeZoomPageRoute<void>;
    route.handleStartBackGesture(progress: 0.5);
    await tester.pump();
    route.handleCancelBackGesture();
    await _frames(tester, 5);
    final here = _page(tester);
    expect(here.width, inExclusiveRange(320, 400));
    double radius() {
      final clip = tester
          .widgetList<ClipRRect>(
            find.ancestor(
              of: find.byKey(_pageKey),
              matching: find.byType(ClipRRect),
            ),
          )
          .last;
      return clip.borderRadius.resolve(TextDirection.ltr).topLeft.x *
          _page(tester).width /
          _screen.width;
    }

    final before = radius();
    expect(before, inExclusiveRange(0, 32));
    final gesture = await tester.startGesture(const Offset(5, 400));
    await _frames(tester, 4);
    _expectRect(_page(tester), here, epsilon: .01);
    await gesture.moveBy(const Offset(32, 0));
    await tester.pump();
    expect(_page(tester).width, closeTo(here.width - .4 * 32, .01));
    await gesture.moveBy(const Offset(-32, 0));
    await tester.pump();
    _expectRect(_page(tester), here, epsilon: .01);
    expect(radius(), closeTo(before, .01));
    await gesture.moveBy(const Offset(220, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(_pageKey), findsNothing);
    expect(_navigatorKey.currentState!.userGestureInProgress, isFalse);
  });

  testWidgets('lifting a second edge touch lets the page finish going back', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();
    final route = _pageRoute(tester) as MornyeZoomPageRoute<void>;
    route.handleStartBackGesture(progress: .4);
    await tester.pump();
    route.handleCancelBackGesture();
    await _frames(tester, 3);
    final here = _page(tester);
    final gesture = await tester.startGesture(const Offset(5, 400));
    await _frames(tester, 3);
    _expectRect(_page(tester), here, epsilon: .01);
    await gesture.up();
    await tester.pumpAndSettle();
    _expectRect(_page(tester), Offset.zero & _screen);
    expect(_navigatorKey.currentState!.userGestureInProgress, isFalse);
  });

  testWidgets('a vertical drag releases the caught page to settle', (
    tester,
  ) async {
    var scrolled = false;
    await _pumpApp(
      tester,
      page: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) => scrolled = true,
      ),
    );
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();
    final route = _pageRoute(tester) as MornyeZoomPageRoute<void>;
    route.handleStartBackGesture(progress: .8);
    await tester.pump();
    route.handleCancelBackGesture();
    await _frames(tester, 6);
    final here = _page(tester);
    expect(here.left, inExclusiveRange(0, 20));
    final gesture = await tester.startGesture(const Offset(19, 400));
    await _frames(tester, 2);
    _expectRect(_page(tester), here, epsilon: .01);
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(scrolled, isTrue);
    await gesture.up();
    await tester.pumpAndSettle();
    _expectRect(_page(tester), Offset.zero & _screen);
    expect(_navigatorKey.currentState!.userGestureInProgress, isFalse);
  });

  testWidgets('a new pop guard can veto the last part of an edge pull', (
    tester,
  ) async {
    final allowed = ValueNotifier(true);
    addTearDown(allowed.dispose);
    await _pumpApp(
      tester,
      page: ValueListenableBuilder<bool>(
        valueListenable: allowed,
        builder: (_, yes, _) =>
            PopScope(canPop: yes, child: const Text('page')),
      ),
    );
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(const Offset(5, 400));
    await gesture.moveBy(const Offset(24, 0));
    await gesture.moveBy(const Offset(270, 0));
    await tester.pump();
    expect(_page(tester).width, lessThan(320));
    allowed.value = false;
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(_pageKey), findsOneWidget);
    _expectRect(_page(tester), Offset.zero & _screen);
    expect(_navigatorKey.currentState!.userGestureInProgress, isFalse);
  });

  testWidgets('the system back swipe drives the page too', (tester) async {
    const codec = StandardMethodCodec();
    Future<void> swipe(String method, [double? progress]) =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.backGesture.name,
          codec.encodeMethodCall(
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

    await _pumpApp(tester);
    final observer = PageBackSwipe(() => [_navigatorKey.currentState]);
    WidgetsBinding.instance.addObserver(observer);
    addTearDown(() => WidgetsBinding.instance.removeObserver(observer));
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();

    await swipe('startBackGesture', 0);
    await swipe('updateBackGestureProgress', 0.5);
    await tester.pump();
    expect(_page(tester).width, moreOrLessEquals(_screen.width * 0.8));

    await swipe('cancelBackGesture');
    await tester.pumpAndSettle();
    _expectRect(_page(tester), Offset.zero & _screen, epsilon: 0);

    // A swipe let go leaves the next close a zoom onto the card.
    final route = _pageRoute(tester);
    _navigatorKey.currentState!.pop();
    await tester.pump();
    await _frames(tester, 3);
    _expectRect(
      _page(tester),
      Rect.lerp(_onCard, Offset.zero & _screen, route.animation!.value)!,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();

    await swipe('startBackGesture', 0);
    await swipe('updateBackGestureProgress', 0.5);
    await tester.pump();
    await swipe('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('page'), findsNothing);
    expect(_navigatorKey.currentState!.userGestureInProgress, isFalse);
  });

  testWidgets('Back during a cancelled zoom leaves the page where it is', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();
    final route = _pageRoute(tester) as MornyeZoomPageRoute<void>;
    route.handleStartBackGesture(progress: 0.5);
    await tester.pump();
    route.handleCancelBackGesture();
    await _frames(tester, 4);
    final returning = _page(tester);
    expect(returning.width, inExclusiveRange(320, 400));
    _navigatorKey.currentState!.pop();
    await tester.pump();
    _expectRect(_page(tester), returning);
    expect(_opacity(tester), 1);
    await _frames(tester, 2);
    expect(_page(tester).width, lessThan(returning.width));
    await tester.pumpAndSettle();
    expect(find.byKey(_pageKey), findsNothing);
  });

  testWidgets('a cancelled back swipe settles without measuring its card', (
    tester,
  ) async {
    await _pumpApp(tester);
    var measurements = 0;
    final route = MornyeZoomPageRoute<void>(
      builder: (_) => const SizedBox.expand(key: _pageKey),
      cardBounds: () {
        measurements++;
        return _card;
      },
    );
    _navigatorKey.currentState!.push(route);
    await tester.pumpAndSettle();
    expect(measurements, greaterThan(0));
    route.handleStartBackGesture(progress: 0.7);
    await tester.pump();
    final width = _page(tester).width;
    measurements = 0;
    route.handleCancelBackGesture();
    await _frames(tester, 4);
    expect(_page(tester).width, greaterThan(width));
    await tester.pumpAndSettle();
    expect(measurements, 0);
    _expectRect(_page(tester), Offset.zero & _screen);
  });

  testWidgets('a page pushed over the zoomed page moves it aside, a card '
      'or a player route over it leaves it in place', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byKey(_cardKey));
    await tester.pumpAndSettle();
    final navigator = _navigatorKey.currentState!;

    navigator.push(
      SteadyPageRoute<void>(builder: (_) => const Scaffold(body: Text('next'))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(_page(tester).left, lessThan(0));
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(_page(tester).left, 0);

    navigator.push(
      MornyeZoomPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('next')),
        cardBounds: () => _card,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getRect(find.byKey(_pageKey, skipOffstage: false)).left, 0);
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();

    // A route with its own transition, as the player's, slides nothing.
    navigator.push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const Scaffold(body: Text('player')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getRect(find.byKey(_pageKey, skipOffstage: false)).left, 0);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
