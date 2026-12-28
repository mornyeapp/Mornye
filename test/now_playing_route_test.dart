import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/routes/player_morph.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart' show PageScalePolicy;

import 'support/app_icon_finder.dart';

const _sheet = Key('player-sheet');
const _surface = ValueKey('player-surface');

/// Whether the player is drawn as a surface at its own bounds, growing or
/// shrinking, rather than as the full page.
bool _morphing(WidgetTester tester) =>
    tester
        .widget<ClipRRect>(find.byKey(_surface, skipOffstage: false))
        .clipBehavior !=
    Clip.none;

class _TestPlayerRoute extends NowPlayingRoute {
  _TestPlayerRoute({
    super.miniPlayerGeometry,
    super.morph,
    super.openingCover,
    super.miniPlayerCard,
  }) : super(child: const SizedBox());

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => const ColoredBox(key: _sheet, color: Colors.black);
}

/// Counts how often the page's own state is told its dependencies changed,
/// which a page moved to a new parent is, along with all of its subtree.
class _DependencyProbe extends StatefulWidget {
  const _DependencyProbe(this.changes);

  final ValueNotifier<int> changes;

  @override
  State<_DependencyProbe> createState() => _DependencyProbeState();
}

class _DependencyProbeState extends State<_DependencyProbe> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.changes.value++;
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: _sheet,
    color: Directionality.of(context) == TextDirection.ltr
        ? Colors.black
        : Colors.white,
  );
}

void main() {
  testWidgets('closing the player keeps the search keyboard dismissed', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    final focus = FocusNode();
    final text = TextEditingController();
    addTearDown(focus.dispose);
    addTearDown(text.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Scaffold(
          body: TextField(focusNode: focus, controller: text),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Unfinished search');
    expect(focus.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    navigator.currentState!.push(_TestPlayerRoute());
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();

    expect(text.text, 'Unfinished search');
    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('closing the player restores focus to a non-editing control', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Scaffold(
          body: TextButton(
            focusNode: focus,
            onPressed: () {},
            child: const Text('Play'),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    navigator.currentState!.push(_TestPlayerRoute());
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('rotation on close discards stale mini-player bounds', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(852, 393);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: MornyeTheme.build(Brightness.dark),
        home: const SizedBox(),
      ),
    );
    navigator.currentState!.push(
      _TestPlayerRoute(
        miniPlayerGeometry: () => (
          surface: const Rect.fromLTWH(80, 310, 700, 52),
          artwork: const Rect.fromLTWH(88, 314, 44, 44),
        ),
      ),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pump();
    expect(_morphing(tester), isTrue);
    tester.view.physicalSize = const Size(393, 852);
    await tester.pump(const Duration(milliseconds: 16));
    expect(_morphing(tester), isFalse);
    await tester.pumpAndSettle();
    expect(find.byKey(_sheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settled player keeps the page below offstage until dragged', (
    tester,
  ) async {
    const below = Key('below-player');
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const SizedBox.expand(key: below),
      ),
    );
    final route = _TestPlayerRoute();
    navigator.currentState!.push(route);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Translucent while it slides in.
    expect(find.byKey(below), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(below), findsNothing);
    expect(find.byKey(below, skipOffstage: false), findsOneWidget);

    route.startDrag();
    route.updateDrag(
      DragUpdateDetails(
        globalPosition: const Offset(0, 120),
        delta: const Offset(0, 120),
        primaryDelta: 120,
      ),
      600,
    );
    await tester.pump();
    expect(find.byKey(below), findsOneWidget);
    route.cancelDrag();
    await tester.pumpAndSettle();
    expect(find.byKey(below), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rotation while covered discards stale mini-player bounds', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: MornyeTheme.build(Brightness.dark),
        home: const SizedBox(),
      ),
    );
    navigator.currentState!.push(
      _TestPlayerRoute(
        miniPlayerGeometry: () => (
          surface: const Rect.fromLTWH(20, 700, 353, 52),
          artwork: const Rect.fromLTWH(28, 704, 44, 44),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The page below is not laid out while hidden, so its mini player still
    // reports portrait bounds after the window turns landscape.
    tester.view.physicalSize = const Size(852, 393);
    await tester.pump();
    navigator.currentState!.pop();
    await tester.pump();
    expect(_morphing(tester), isFalse);
    await tester.pumpAndSettle();
    expect(find.byKey(_sheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'player fills safe areas and reveals the page only when dragged in $brightness',
      (tester) async {
        tester.view.physicalSize = const Size(393, 852);
        tester.view.devicePixelRatio = 1;
        tester.view.padding = FakeViewPadding(top: 59, bottom: 34);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPadding);
        final navigator = GlobalKey<NavigatorState>();
        final capture = GlobalKey();
        const background = Color(0xffff00ff);
        final theme = MornyeTheme.build(brightness);
        final playerBackground = theme.colorScheme.surface;
        await tester.pumpWidget(
          RepaintBoundary(
            key: capture,
            child: ProviderScope(
              overrides: [
                currentMediaItemProvider.overrideWithBuild(
                  (ref, notifier) => Stream.value(null),
                ),
              ],
              child: MaterialApp(
                navigatorKey: navigator,
                theme: theme,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: ColoredBox(
                  color: background,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
        final route = NowPlayingRoute(child: const NowPlayingScreen());
        navigator.currentState!.push(route);
        await tester.pumpAndSettle();

        Future<void> expectColorAt(int x, int y, Color expected) async {
          final pixel = await tester.runAsync(() async {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(capture),
            );
            final image = await boundary.toImage();
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final offset = (y * image.width + x) * 4;
            final color = Color.fromARGB(
              bytes.getUint8(offset + 3),
              bytes.getUint8(offset),
              bytes.getUint8(offset + 1),
              bytes.getUint8(offset + 2),
            );
            image.dispose();
            return color;
          });
          expect(pixel, expected);
        }

        await expectColorAt(196, 30, playerBackground);
        await expectColorAt(1, 1, playerBackground);
        await expectColorAt(196, 840, playerBackground);
        expect(tester.getTopLeft(find.byType(AppBar).last).dy, 0);
        expect(
          tester.getTopLeft(findAppIcon(Icons.keyboard_arrow_down)).dy,
          greaterThanOrEqualTo(59),
        );
        route.startDrag();
        route.updateDrag(
          DragUpdateDetails(
            globalPosition: const Offset(0, 213),
            delta: const Offset(0, 213),
            primaryDelta: 213,
          ),
          852,
        );
        await tester.pump();
        await expectColorAt(196, 100, background);
        await expectColorAt(196, 243, playerBackground);
        route.cancelDrag();
        await tester.pumpAndSettle();
        await expectColorAt(196, 30, playerBackground);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final reducedMotion in [false, true]) {
    testWidgets('Mornye player opens and closes at once only under reduced '
        'motion ($reducedMotion)', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      if (reducedMotion) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: MornyeTheme.build(Brightness.dark),
          home: const SizedBox(),
        ),
      );
      navigator.currentState!.push(_TestPlayerRoute());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final top = tester.getTopLeft(find.byKey(_sheet)).dy;
      if (reducedMotion) {
        expect(top, 0);
      } else {
        expect(top, greaterThan(0));
      }
      await tester.pumpAndSettle();

      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(_sheet), reducedMotion ? findsNothing : findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(_sheet), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the Mornye page moves with round corners and rests square', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: MornyeTheme.build(Brightness.dark),
        home: const SizedBox(),
      ),
    );
    const corners = ValueKey('player-slide-corners');
    const minimize = _surface;
    ClipRRect clip(Key key) => tester.widget<ClipRRect>(find.byKey(key));
    navigator.currentState!.push(
      _TestPlayerRoute(
        miniPlayerGeometry: () => (
          surface: const Rect.fromLTWH(16, 700, 368, 56),
          artwork: const Rect.fromLTWH(24, 706, 44, 44),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getTopLeft(find.byKey(_sheet)).dy, greaterThan(32));
    expect(
      clip(corners).borderRadius,
      const BorderRadius.vertical(top: Radius.circular(32)),
    );
    expect(clip(corners).clipBehavior, Clip.antiAlias);
    await tester.pumpAndSettle();
    expect(clip(corners).clipBehavior, Clip.none);

    navigator.currentState!.pop();
    await tester.pump();
    // Frames that come on time: one long step would read as a late frame.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getTopLeft(find.byKey(minimize)).dy, greaterThan(32));
    expect(clip(minimize).borderRadius, BorderRadius.circular(32));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material page slides up with square corners', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    navigator.currentState!.push(_TestPlayerRoute());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getTopLeft(find.byKey(_sheet)).dy, greaterThan(0));
    expect(find.byKey(const ValueKey('player-slide-corners')), findsNothing);
    await tester.pumpAndSettle();
  });

  for (final (opening, close) in [
    ('tap', true),
    ('preview', true),
    ('preview', false),
    ('cover', true),
    ('cover', false),
    ('bar', false),
    ('header', true),
  ]) {
    testWidgets('a downward drag catches the growing player '
        'without jumping ($opening, close: $close)', (tester) async {
      const size = Size(400, 800);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: opening == 'bar' || opening == 'header'
              ? AppTheme.light()
              : MornyeTheme.build(Brightness.dark),
          home: const SizedBox(),
        ),
      );
      const bar = Rect.fromLTWH(16, 700, 368, 56);
      NowPlayingRoute.debugRestingCover = (
        size: size,
        bounds: const Rect.fromLTWH(40, 90, 320, 320),
      );
      addTearDown(() => NowPlayingRoute.debugRestingCover = null);
      final route = NowPlayingRoute(
        initialOpenProgress: opening == 'tap' || opening == 'bar' ? 0 : 0.35,
        openingCover: opening == 'cover'
            ? (_) => const ColoredBox(color: Colors.red)
            : null,
        dragPage: opening == 'preview'
            ? const ColoredBox(color: Colors.blue)
            : null,
        miniPlayerHeader: opening == 'header'
            ? (_) => const SizedBox.expand()
            : null,
        miniPlayerGeometry: () =>
            (surface: bar, artwork: const Rect.fromLTWH(24, 706, 44, 44)),
        morph: MornyeMotion.standard,
        child: const ColoredBox(key: _sheet, color: Colors.black),
      );
      navigator.currentState!.push(route);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      Rect surface() => tester.getRect(find.byKey(_surface));
      double surfaceAlpha() => tester
          .widget<Opacity>(
            find
                .descendant(
                  of: find.byKey(_surface),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;
      void pull(double distance) => route.updateDrag(
        DragUpdateDetails(
          globalPosition: Offset.zero,
          delta: Offset(0, distance),
          primaryDelta: distance,
        ),
        800,
      );

      double page() {
        if (opening == 'header') {
          final header = find.byKey(const ValueKey('player-mini-handover'));
          return header.evaluate().isEmpty
              ? 0
              : tester.widget<Opacity>(header).opacity;
        }
        if (opening != 'preview') return route.handoffContentOpacity.value;
        final copy = find.byKey(const ValueKey('player-drag-page'));
        return copy.evaluate().isEmpty
            ? 0
            : tester.widget<Opacity>(copy).opacity;
      }

      final before = surface();
      final content = page();
      expect(before.top, inExclusiveRange(100, bar.top));
      if (opening == 'cover' || opening == 'preview') {
        expect(content, inExclusiveRange(0, 1));
      }
      route.startDrag();
      await tester.pump();
      expect(surface().top, closeTo(before.top, 0.01));
      expect(surface().width, closeTo(before.width, 0.01));
      expect(page(), closeTo(content, 0.001));
      expect(NowPlayingRoute.coverLanding.value, opening == 'cover');
      pull(20);
      await tester.pump();
      expect(surface().top, closeTo(before.top + 20, 0.01));
      if (close) {
        if (opening == 'tap' || opening == 'header') {
          pull(0.9 * bar.top - surface().top);
          await tester.pump();
          expect(surfaceAlpha(), closeTo(opening == 'tap' ? 0.5 : 1, 0.001));
          if (opening == 'header') expect(page(), closeTo(.6, .001));
        }
        final held = surface();
        final opacity = page();
        final alpha = surfaceAlpha();
        BorderRadiusGeometry corners() =>
            tester.widget<ClipRRect>(find.byKey(_surface)).borderRadius;
        final radius = corners();
        route.endDrag(DragEndDetails(primaryVelocity: 0), 800);
        await tester.pump();
        expect(surface(), held);
        expect(corners(), radius);
        expect(surfaceAlpha(), closeTo(alpha, 0.001));
        expect(page(), closeTo(opacity, 0.001));
        await tester.pumpAndSettle();
        expect(find.byKey(_surface), findsNothing);
      } else {
        if (opening == 'preview') {
          // Reaching the top retires the original song preview, even if
          // the same finger immediately reverses direction again.
          pull(-surface().top - 1);
          await tester.pump();
          expect(page(), 0);
          pull(420);
          await tester.pump();
          expect(page(), 0);
        }
        route.cancelDrag();
        if (opening == 'cover') {
          // The moving cover lies above the player. It must not swallow a
          // second finger catching the return spring.
          await tester.pump();
          final caught = surface();
          final cover = find.byKey(const ValueKey('player-rising-cover'));
          final point = tester.getCenter(cover);
          expect(caught.contains(point), isTrue);
          final finger = await tester.startGesture(point);
          await finger.moveBy(const Offset(0, 30));
          await tester.pump();
          expect(surface().top, closeTo(caught.top + 30, 2));
          await finger.cancel();
        }
        await tester.pumpAndSettle();
        expect(surface(), const Rect.fromLTWH(0, 0, 400, 800));
        expect(route.isCurrent, isTrue);
        expect(route.handoffContentOpacity.value, 1);
      }
      expect(NowPlayingRoute.coverLanding.value, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  group('Material morph', () {
    const mini = Rect.fromLTWH(0, 700, 400, 72);
    const morph = AppMotionSpec(Duration(milliseconds: 500), Curves.linear);
    const surface = _surface;
    const minimize = _surface;

    Future<GlobalKey<NavigatorState>> pumpApp(
      WidgetTester tester, {
      bool lowEnd = false,
    }) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: AppTheme.light(),
          builder: (context, child) =>
              PageScalePolicy(lowEnd: lowEnd, child: child!),
          home: const SizedBox(),
        ),
      );
      return navigator;
    }

    _TestPlayerRoute route({AppMotionSpec spec = morph}) => _TestPlayerRoute(
      miniPlayerGeometry: () =>
          (surface: mini, artwork: const Rect.fromLTWH(12, 714, 44, 44)),
      morph: spec,
    );

    // Frames that come on time: a longer step reads as a late frame.
    Future<void> frames(WidgetTester tester, int count) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> backGesture(
      WidgetTester tester,
      String method, [
      double? progress,
    ]) => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/backgesture',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(
          method,
          progress == null
              ? null
              : {
                  'touchOffset': [5.0, 400.0],
                  'progress': progress,
                  'swipeEdge': 0,
                },
        ),
      ),
      (_) {},
    );

    final devices = ValueVariant<bool>({false, true});
    testWidgets('a narrow player follows the scale policy both ways', (
      tester,
    ) async {
      final lowEnd = devices.currentValue!;
      final navigator = await pumpApp(tester, lowEnd: lowEnd);
      navigator.currentState!.push(
        _TestPlayerRoute(
          miniPlayerGeometry: () => (
            surface: const Rect.fromLTWH(40, 700, 320, 72),
            artwork: const Rect.fromLTWH(52, 714, 44, 44),
          ),
          morph: morph,
        ),
      );
      await tester.pump();
      await tester.pump();
      await frames(tester, 6);
      final transform = find
          .descendant(of: find.byKey(surface), matching: find.byType(Transform))
          .first;
      void checkScale() {
        final scaled = tester.widget<Transform>(transform);
        final width = tester.getSize(find.byKey(surface)).width;
        expect(width, inExclusiveRange(320, 400));
        expect(scaled.transform.entry(0, 0), closeTo(width / 400, 0.001));
        expect(scaled.filterQuality, lowEnd ? null : FilterQuality.low);
      }

      checkScale();
      // Its fade is outside the scaled picture, not a second pass inside it.
      expect(
        find.descendant(of: transform, matching: find.byType(Opacity)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(surface),
          matching: find.byType(Opacity),
        ),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(_morphing(tester), isFalse);
      navigator.currentState!.pop();
      await tester.pump();
      await frames(tester, 4);
      checkScale();
      await tester.pumpAndSettle();
    }, variant: devices);

    testWidgets('the player grows out of the mini player and shrinks back', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      final player = route();
      navigator.currentState!.push(player);
      // The first frame lays the route out offstage to measure Heroes.
      await tester.pump();
      await tester.pump();
      expect(tester.getRect(find.byKey(surface)), mini);
      expect(
        tester.widget<ClipRRect>(find.byKey(surface)).clipBehavior,
        Clip.hardEdge,
      );
      // The player's own content comes in behind the growing surface.
      final content = player.contentOpacity(
        CurveTween(curve: const Interval(0.4, 1)),
      );
      expect(content.value, 0);
      await frames(tester, 9);
      final growing = tester.getRect(find.byKey(surface));
      expect(growing.top, inExclusiveRange(0, mini.top));
      expect(growing.bottom, inInclusiveRange(mini.bottom, 800));
      expect(growing.height, greaterThan(mini.height));
      // The content shows by how far open the surface is.
      expect(content.value, inExclusiveRange(0, 0.2));
      await tester.pumpAndSettle();
      expect(content.value, 1);
      expect(_morphing(tester), isFalse);
      expect(
        tester.getRect(find.byKey(_sheet)),
        const Rect.fromLTWH(0, 0, 400, 800),
      );

      navigator.currentState!.pop();
      await tester.pump();
      // The shrink only moves toward the mini player, never past it, at
      // the pace of the entrance: most of the way after a tenth of a
      // second, yet still short of the bar, and done in about a third.
      var previousTop = 0.0;
      var previousContent = 1.0;
      var elapsed = Duration.zero;
      while (find.byKey(minimize).evaluate().isNotEmpty) {
        final top = tester.getRect(find.byKey(minimize)).top;
        expect(top, greaterThanOrEqualTo(previousTop));
        expect(top, lessThanOrEqualTo(mini.top + 0.01));
        if (elapsed == const Duration(milliseconds: 96)) {
          expect(top, inExclusiveRange(mini.top * 0.6, mini.top * 0.9));
        }
        // The content leaves with the surface and never comes back.
        expect(content.value, lessThanOrEqualTo(previousContent));
        previousContent = content.value;
        // The surface is solid until a fifth of the way from the bar, so
        // the page below is never read through a whole screen of it.
        final opacity = tester
            .widget<Opacity>(
              find
                  .descendant(
                    of: find.byKey(minimize),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity;
        if (top < mini.top * 0.8 - 0.01) expect(opacity, 1);
        previousTop = top;
        await tester.pump(const Duration(milliseconds: 16));
        elapsed += const Duration(milliseconds: 16);
      }
      expect(previousTop, greaterThan(mini.top - 20));
      expect(previousContent, 0);
      expect(elapsed, greaterThan(const Duration(milliseconds: 240)));
      expect(elapsed, lessThan(const Duration(milliseconds: 420)));
      expect(find.byKey(_sheet), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an opening that starts late does not leap open', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      final player = route();
      navigator.currentState!.push(player);
      await tester.pump();
      await tester.pump();
      // The player's first frame took a fifth of the opening.
      await tester.pump(const Duration(milliseconds: 100));
      final first = tester.getRect(find.byKey(surface)).top;
      expect(first, greaterThan(mini.top * 0.95));
      // Then it grows every frame, and plays whole: it is still growing
      // when the opening's own time is over.
      var last = first;
      for (var elapsed = 116; elapsed < 500; elapsed += 16) {
        await frames(tester, 1);
        final top = tester.getRect(find.byKey(surface)).top;
        expect(top, lessThan(last));
        last = top;
      }
      expect(last, greaterThan(0));
      await frames(tester, 8);
      expect(_morphing(tester), isFalse);
      expect(
        tester.getRect(find.byKey(_sheet)),
        const Rect.fromLTWH(0, 0, 400, 800),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the growing surface is solid within its first frames', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      navigator.currentState!.push(route());
      await tester.pump();
      await tester.pump();
      double opacity() => tester
          .widget<Opacity>(
            find.descendant(
              of: find.byKey(surface),
              matching: find.byType(Opacity),
            ),
          )
          .opacity;
      // Under a fifth of the way open the mini player still hands over.
      await frames(tester, 3);
      expect(opacity(), inExclusiveRange(0, 1));
      await frames(tester, 4);
      expect(opacity(), 1);
      // Solid while most of the way is still ahead of it.
      expect(
        tester.getRect(find.byKey(surface)).top,
        greaterThan(mini.top * 0.7),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    group('the cover flight', () {
      const miniArt = Rect.fromLTWH(12, 714, 44, 44);
      const playerArt = Rect.fromLTWH(0, 0, 400, 400);
      const miniCover = Key('mini-cover');
      const playerCover = Key('player-cover');

      /// A page with the mini player's cover Hero, and a player whose page
      /// holds the full cover Hero, both set up as the Material player's.
      Future<(GlobalKey<NavigatorState>, NowPlayingRoute)> pumpCovers(
        WidgetTester tester, {
        MiniPlayerCard? card,
        Rect? playerRect,
        double initialOpenProgress = 0,
        AppMotionSpec motion = morph,
      }) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final navigator = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigator,
            theme: AppTheme.light(),
            home: Stack(
              children: [
                Positioned.fromRect(
                  rect: miniArt,
                  child: const Hero(
                    tag: kNowPlayingArtworkHeroTag,
                    createRectTween: NowPlayingRoute.landingFlight,
                    flightShuttleBuilder: NowPlayingRoute.coverShuttle,
                    transitionOnUserGestures: true,
                    child: ColoredBox(key: miniCover, color: Colors.red),
                  ),
                ),
              ],
            ),
          ),
        );
        final player = NowPlayingRoute(
          miniPlayerGeometry: () => (surface: mini, artwork: miniArt),
          initialOpenProgress: initialOpenProgress,
          morph: motion,
          miniPlayerCard: card == null ? null : () => card,
          child: Builder(
            builder: (context) => Stack(
              children: [
                Positioned.fromRect(
                  rect: playerRect ?? playerArt,
                  child: Hero(
                    tag: kNowPlayingArtworkHeroTag,
                    createRectTween: NowPlayingRoute.coverFlightOf(context),
                    curve: Curves.linear,
                    transitionOnUserGestures: true,
                    child: const ColoredBox(
                      key: playerCover,
                      color: Colors.blue,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        return (navigator, player);
      }

      Rect surfaceRect(WidgetTester tester) =>
          tester.getRect(find.byKey(surface));

      // Offstage copies are skipped: in flight this is the flying cover.
      Rect? coverRect(WidgetTester tester) {
        final cover = find.byKey(playerCover);
        return cover.evaluate().isEmpty ? null : tester.getRect(cover);
      }

      /// The cover is as far between [from] and [to] as the surface is
      /// between [surfaceFrom] and [surfaceTo].
      void expectInStep(
        WidgetTester tester, {
        required Rect from,
        required Rect to,
        required Rect surfaceFrom,
        required Rect surfaceTo,
      }) {
        final progress =
            (surfaceRect(tester).top - surfaceFrom.top) /
            (surfaceTo.top - surfaceFrom.top);
        final cover = coverRect(tester)!;
        final expected = Rect.lerp(from, to, progress)!;
        expect(cover.top, moreOrLessEquals(expected.top, epsilon: 1));
        expect(cover.width, moreOrLessEquals(expected.width, epsilon: 1));
      }

      testWidgets('keeps step with the surface both ways', (tester) async {
        final (navigator, player) = await pumpCovers(tester);
        navigator.currentState!.push(player);
        await tester.pump();
        await tester.pump();
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expectInStep(
            tester,
            from: miniArt,
            to: playerArt,
            surfaceFrom: mini,
            surfaceTo: Offset.zero & const Size(400, 800),
          );
        }
        await tester.pumpAndSettle();

        navigator.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        var frames = 0;
        while (find.byKey(surface).evaluate().isNotEmpty &&
            surfaceRect(tester).top < mini.top - 1) {
          expectInStep(
            tester,
            from: playerArt,
            to: miniArt,
            surfaceFrom: Offset.zero & const Size(400, 800),
            surfaceTo: mini,
          );
          frames++;
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(frames, greaterThan(5));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byKey(miniCover)), miniArt);
        expect(tester.takeException(), isNull);
      });

      for (final bar in [true, false]) {
        testWidgets('a caught cover returns after reaching the '
            '${bar ? 'bar' : 'top'}', (tester) async {
          final (navigator, player) = await pumpCovers(tester);
          navigator.currentState!.push(player);
          await tester.pump();
          await tester.pump();
          await frames(tester, 4);
          expect(surfaceRect(tester).top, inExclusiveRange(0, mini.top));
          expect(coverRect(tester), isNotNull);
          player.startDrag();
          Future<void> pull(double distance) async {
            player.updateDrag(
              DragUpdateDetails(
                globalPosition: Offset.zero,
                delta: Offset(0, distance),
                primaryDelta: distance,
              ),
              800,
            );
            await tester.pump();
          }

          final edge = bar ? mini.top : 0.0;
          await pull(edge - surfaceRect(tester).top + (bar ? 1 : -1));
          expect(surfaceRect(tester).top, closeTo(edge, .01));
          await pull(bar ? -100 : 100);
          expect(
            surfaceRect(tester).top,
            closeTo(bar ? mini.top - 100 : 100, .01),
          );
          expect(coverRect(tester), isNotNull);
          expectInStep(
            tester,
            from: miniArt,
            to: playerArt,
            surfaceFrom: mini,
            surfaceTo: Offset.zero & const Size(400, 800),
          );
          if (bar) {
            player.cancelDrag();
            await tester.pumpAndSettle();
            expect(coverRect(tester), playerArt);
          } else {
            await pull(mini.top);
            player.endDrag(DragEndDetails(primaryVelocity: 0), 800);
            await tester.pumpAndSettle();
            expect(player.isCurrent, isFalse);
            expect(tester.getRect(find.byKey(miniCover)), miniArt);
          }
        });
      }

      for (final (handoff, pullPastTop) in [
        (.4, false),
        (.4, true),
        (0.0, true),
      ]) {
        testWidgets('a drag catches the opening overshoot and releases it '
            '(handoff: $handoff, past the top: $pullPastTop)', (tester) async {
          final spring = SpringCurve.expressiveDefault;
          final (navigator, player) = await pumpCovers(
            tester,
            initialOpenProgress: handoff,
            motion: AppMotionSpec(spring.duration, spring),
          );
          navigator.currentState!.push(player);
          await tester.pump();
          await tester.pump();
          for (var i = 0; i < 30 && surfaceRect(tester).top >= -1; i++) {
            await frames(tester, 1);
          }
          final at = surfaceRect(tester);
          expect(at.top, lessThan(-1));
          player.startDrag();
          await tester.pump();
          await frames(tester, 2);
          expect(surfaceRect(tester).top, closeTo(at.top, .01));
          expect(surfaceRect(tester).height, closeTo(at.height, .01));
          expect(player.animation!.status, AnimationStatus.forward);

          Future<void> pull(double distance) async {
            final top = surfaceRect(tester).top;
            player.updateDrag(
              DragUpdateDetails(
                globalPosition: Offset.zero,
                delta: Offset(0, distance),
                primaryDelta: distance,
              ),
              800,
            );
            await tester.pump();
            expect(surfaceRect(tester).top, closeTo(top + distance, .01));
          }

          await pull(-at.top / 2);
          expectInStep(
            tester,
            from: miniArt,
            to: playerArt,
            surfaceFrom: mini,
            surfaceTo: Offset.zero & const Size(400, 800),
          );
          if (pullPastTop) {
            await pull(70 - surfaceRect(tester).top);
            expectInStep(
              tester,
              from: miniArt,
              to: playerArt,
              surfaceFrom: mini,
              surfaceTo: Offset.zero & const Size(400, 800),
            );
          }
          final held = surfaceRect(tester);
          player.endDrag(DragEndDetails(primaryVelocity: 0), 800);
          await tester.pump();
          expect(surfaceRect(tester).top, closeTo(held.top, .01));
          await frames(tester, 1);
          expect(surfaceRect(tester).top.abs(), lessThan(held.top.abs()));
          await tester.pumpAndSettle();
          expect(surfaceRect(tester).top, 0);
          expect(coverRect(tester), playerArt);
          expect(player.isCurrent, isTrue);
          expect(tester.takeException(), isNull);
        });
      }

      for (final handoff in [0.0, .4]) {
        testWidgets('a flick closes the cover from the caught overshoot '
            '(handoff: $handoff)', (tester) async {
          final spring = SpringCurve.expressiveDefault;
          final (navigator, player) = await pumpCovers(
            tester,
            initialOpenProgress: handoff,
            motion: AppMotionSpec(spring.duration, spring),
          );
          navigator.currentState!.push(player);
          await tester.pump();
          await tester.pump();
          for (var i = 0; i < 30 && surfaceRect(tester).top >= -1; i++) {
            await frames(tester, 1);
          }
          player.startDrag();
          await tester.pump();
          final held = coverRect(tester)!;
          expect(held.top, lessThan(-1));
          player.endDrag(
            DragEndDetails(
              velocity: const Velocity(pixelsPerSecond: Offset(0, 1200)),
              primaryVelocity: 1200,
            ),
            800,
          );
          await tester.pump();
          expect(coverRect(tester)!.top, closeTo(held.top, .01));
          expect(coverRect(tester)!.width, closeTo(held.width, .01));
          await frames(tester, 1);
          expectInStep(
            tester,
            from: playerArt,
            to: miniArt,
            surfaceFrom: Offset.zero & const Size(400, 800),
            surfaceTo: mini,
          );
          await tester.pumpAndSettle();
          expect(player.isCurrent, isFalse);
          expect(tester.getRect(find.byKey(miniCover)), miniArt);
        });
      }

      testWidgets('lands from where a drag left the cover', (tester) async {
        final (navigator, player) = await pumpCovers(tester);
        navigator.currentState!.push(player);
        await tester.pumpAndSettle();
        player.startDrag();
        player.updateDrag(
          DragUpdateDetails(
            globalPosition: const Offset(0, 280),
            delta: const Offset(0, 280),
            primaryDelta: 280,
          ),
          800,
        );
        await tester.pump();
        final held = playerArt.shift(const Offset(0, 280));
        expect(coverRect(tester), held);

        player.endDrag(DragEndDetails(primaryVelocity: 0), 800);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        // The flight starts where the page held the cover, at its size.
        expect(coverRect(tester)!.width, greaterThan(playerArt.width * 0.85));
        var frames = 0;
        while (find.byKey(surface).evaluate().isNotEmpty &&
            surfaceRect(tester).top < mini.top - 1) {
          expectInStep(
            tester,
            from: held,
            to: miniArt,
            surfaceFrom: const Rect.fromLTWH(0, 280, 400, 800),
            surfaceTo: mini,
          );
          frames++;
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(frames, greaterThan(3));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byKey(miniCover)), miniArt);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a back gesture flies the cover onto the mini player', (
        tester,
      ) async {
        final (navigator, player) = await pumpCovers(tester);
        navigator.currentState!.push(player);
        await tester.pumpAndSettle();
        const full = Rect.fromLTWH(0, 0, 400, 800);

        // A cancelled gesture puts the cover back in the page.
        await backGesture(tester, 'startBackGesture', 0);
        await backGesture(tester, 'updateBackGestureProgress', 0.5);
        await tester.pump();
        expect(surfaceRect(tester).top, greaterThan(0));
        expectInStep(
          tester,
          from: playerArt,
          to: miniArt,
          surfaceFrom: full,
          surfaceTo: mini,
        );
        await backGesture(tester, 'cancelBackGesture');
        await tester.pumpAndSettle();
        expect(coverRect(tester), playerArt);

        await backGesture(tester, 'startBackGesture', 0);
        await backGesture(tester, 'updateBackGestureProgress', 0.6);
        await tester.pump();
        final released = coverRect(tester)!;
        expect(released.top, greaterThan(0));
        await backGesture(tester, 'commitBackGesture');
        await tester.pump();
        expect(coverRect(tester)!.top, closeTo(released.top, 1));
        var frames = 0;
        while (find.byKey(surface).evaluate().isNotEmpty &&
            surfaceRect(tester).top < mini.top - 1) {
          expectInStep(
            tester,
            from: playerArt,
            to: miniArt,
            surfaceFrom: full,
            surfaceTo: mini,
          );
          frames++;
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(frames, greaterThan(3));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byKey(miniCover)), miniArt);
        expect(find.byKey(playerCover), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a player closed while opening takes its cover back', (
        tester,
      ) async {
        final (navigator, player) = await pumpCovers(tester);
        navigator.currentState!.push(player);
        await tester.pump();
        await tester.pump();
        await frames(tester, 8);
        navigator.currentState!.pop();
        await tester.pump();
        var frameCount = 0;
        while (find.byKey(surface).evaluate().isNotEmpty &&
            surfaceRect(tester).top < mini.top - 1) {
          expectInStep(
            tester,
            from: miniArt,
            to: playerArt,
            surfaceFrom: mini,
            surfaceTo: const Rect.fromLTWH(0, 0, 400, 800),
          );
          frameCount++;
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(frameCount, greaterThan(3));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byKey(miniCover)), miniArt);
        expect(tester.takeException(), isNull);
      });

      const card = (radius: 20.0, fill: Colors.grey, coverRadius: 10.0);
      const flight = ValueKey('player-cover-flight');
      double flightRadius(WidgetTester tester) =>
          (tester.widget<ClipRRect>(find.byKey(flight)).borderRadius
                  as BorderRadius)
              .topLeft
              .x;

      testWidgets('a square cover keeps the card slot\'s corner both ways', (
        tester,
      ) async {
        final (navigator, player) = await pumpCovers(tester, card: card);
        navigator.currentState!.push(player);
        await tester.pump();
        await tester.pump();
        expect(tester.getRect(find.byKey(flight)), miniArt);
        expect(flightRadius(tester), 10);
        // Drawn at the player's size and scaled, so its own corner shrinks.
        expect(tester.getSize(find.byKey(playerCover)).width, playerArt.width);
        expect(
          tester.getRect(find.byKey(playerCover)).width,
          closeTo(miniArt.width, 0.5),
        );
        expect(
          find.descendant(
            of: find.byKey(flight),
            matching: find.byType(FittedBox),
          ),
          findsOneWidget,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(flight), findsNothing);

        navigator.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byKey(flight), findsOneWidget);
        Rect? last;
        while (find.byKey(flight).evaluate().isNotEmpty) {
          expect(flightRadius(tester), 10);
          last = tester.getRect(find.byKey(flight));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(last!.width, closeTo(miniArt.width, 1));
        expect(last.top, closeTo(miniArt.top, 1));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('a cover across the page rounds into the slot on landing', (
        tester,
      ) async {
        final (navigator, player) = await pumpCovers(
          tester,
          card: card,
          playerRect: const Rect.fromLTWH(0, 0, 400, 480),
        );
        navigator.currentState!.push(player);
        await tester.pumpAndSettle();
        navigator.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byKey(flight), findsOneWidget);
        var previous = -1.0;
        var last = 0.0;
        while (find.byKey(flight).evaluate().isNotEmpty) {
          last = flightRadius(tester);
          // Square across the page, round only as it nears the slot.
          expect(last, greaterThanOrEqualTo(previous - 0.01));
          previous = last;
          expect(
            find.descendant(
              of: find.byKey(flight),
              matching: find.byType(FittedBox),
            ),
            findsNothing,
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(last, closeTo(10, 0.5));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    });

    group('from a floating card', () {
      const card = Rect.fromLTWH(12, 664, 376, 64);
      const cardArt = Rect.fromLTWH(22, 674, 44, 44);
      const fill = Color(0xff34404c);
      const fillKey = ValueKey('player-card-fill');

      _TestPlayerRoute cardRoute() => _TestPlayerRoute(
        miniPlayerGeometry: () => (surface: card, artwork: cardArt),
        morph: morph,
        miniPlayerCard: () => (radius: 20, fill: fill, coverRadius: 10),
      );

      DragUpdateDetails by(double dy) => DragUpdateDetails(
        globalPosition: Offset(0, dy),
        delta: Offset(0, dy),
        primaryDelta: dy,
      );

      double radius(WidgetTester tester) =>
          (tester.widget<ClipRRect>(find.byKey(surface)).borderRadius
                  as BorderRadius)
              .topLeft
              .x;

      /// The card's fill over the page, 0 when it shows none.
      double veil(WidgetTester tester) {
        final box = tester.widget<DecoratedBox>(find.byKey(fillKey));
        final color = (box.decoration as BoxDecoration).color;
        if (color == null) return 0;
        expect(color.withValues(alpha: 1), fill);
        return color.a;
      }

      testWidgets('starts and ends in the card\'s corner and fill', (
        tester,
      ) async {
        final navigator = await pumpApp(tester);
        navigator.currentState!.push(cardRoute());
        await tester.pump();
        await tester.pump();
        expect(tester.getRect(find.byKey(surface)), card);
        expect(radius(tester), 20);
        expect(veil(tester), 1);
        var lastRadius = 20.0;
        var lastVeil = 1.0;
        while (_morphing(tester)) {
          final r = radius(tester);
          final v = veil(tester);
          // Both only ever leave the card, and never by a step.
          expect(r, lessThanOrEqualTo(lastRadius + 0.001));
          expect(lastRadius - r, lessThan(3));
          expect(v, lessThanOrEqualTo(lastVeil + 0.001));
          expect(lastVeil - v, lessThan(0.25));
          lastRadius = r;
          lastVeil = v;
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(lastRadius, lessThan(1));
        expect(veil(tester), 0);
        expect(
          tester.getRect(find.byKey(_sheet)),
          const Rect.fromLTWH(0, 0, 400, 800),
        );

        navigator.currentState!.pop();
        await tester.pump();
        lastRadius = 0;
        lastVeil = 0;
        Rect? lastRect;
        while (find.byKey(surface).evaluate().isNotEmpty) {
          final r = radius(tester);
          final v = veil(tester);
          expect(r, greaterThanOrEqualTo(lastRadius - 0.001));
          expect(r - lastRadius, lessThan(5));
          expect(v, greaterThanOrEqualTo(lastVeil - 0.001));
          lastRadius = r;
          lastVeil = v;
          lastRect = tester.getRect(find.byKey(surface));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(lastRadius, closeTo(20, 0.5));
        expect(lastVeil, closeTo(1, 0.02));
        expect(lastRect!.top, closeTo(card.top, 2));
        expect(lastRect.width, closeTo(card.width, 2));
        expect(tester.takeException(), isNull);
      });

      testWidgets('a phone held upright shrinks into the card under the '
          'finger instead of sliding', (tester) async {
        final navigator = await pumpApp(tester);
        final player = cardRoute();
        navigator.currentState!.push(player);
        await tester.pumpAndSettle();
        player.startDrag();
        player.updateDrag(by(166), 800);
        await tester.pump();
        // The surface's top edge stays under the finger, from the screen's
        // top to the card's.
        expect(player.morphFrame?.open, closeTo(1 - 166 / card.top, 0.001));
        expect(tester.getTopLeft(find.byKey(surface)).dy, closeTo(166, 0.01));
        expect(tester.getTopLeft(find.byKey(_sheet)).dy, 0);
        // Reaching the card before release still lets the finger reverse.
        player.updateDrag(by(card.top - 166), 800);
        await tester.pump();
        expect(tester.getRect(find.byKey(surface)), card);
        player.updateDrag(by(166 - card.top), 800);
        await tester.pump();
        expect(tester.getTopLeft(find.byKey(surface)).dy, closeTo(166, 0.01));
        player.endDrag(DragEndDetails(primaryVelocity: 0), 800);
        await tester.pumpAndSettle();
        expect(player.isCurrent, isTrue);
        expect(player.morphFrame, isNull);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a phone player tints the exposed edges and the whole page '
          'if the player disappears during the drag', (tester) async {
        final navigator = await pumpApp(tester);
        final visible = ValueNotifier(true);
        addTearDown(visible.dispose);
        final player = NowPlayingRoute(
          miniPlayerGeometry: () => (surface: card, artwork: cardArt),
          morph: morph,
          miniPlayerCard: () => (radius: 20, fill: fill, coverRadius: 10),
          child: ValueListenableBuilder(
            valueListenable: visible,
            builder: (context, show, _) => show
                ? const ColoredBox(
                    color: Colors.white,
                    child: PlayerMorphPart(role: PlayerMorphRole.band),
                  )
                : const SizedBox.shrink(),
          ),
        );
        navigator.currentState!.push(player);
        await tester.pumpAndSettle();
        player.startDrag();
        player.updateDrag(by(166), 800);
        await tester.pump();

        List<Rect> tinted() {
          final stack = tester.widget<Stack>(
            find
                .ancestor(of: find.byKey(surface), matching: find.byType(Stack))
                .first,
          );
          final rects = <Rect>[];
          expect(
            tester.renderObject(find.byWidget(stack.children.first)),
            paints..everything((method, args) {
              if (method == #drawRect) rects.add(args.first as Rect);
              return true;
            }),
          );
          return rects;
        }

        final strips = tinted();
        final bounds = tester.getRect(find.byKey(surface));
        expect(strips.any((r) => r.contains(bounds.center)), isFalse);
        for (final point in [
          bounds.topCenter,
          bounds.bottomCenter,
          bounds.centerLeft,
          bounds.centerRight,
          bounds.topLeft,
          bounds.bottomRight,
        ]) {
          expect(strips.where((r) => r.contains(point)), hasLength(1));
        }
        visible.value = false;
        await tester.pump();
        expect(tinted(), [const Rect.fromLTWH(0, 0, 400, 800)]);
        player.cancelDrag();
        await tester.pumpAndSettle();
      });

      testWidgets('a drag catches a cancelled back swipe where it is', (
        tester,
      ) async {
        final navigator = await pumpApp(tester);
        final player = cardRoute();
        navigator.currentState!.push(player);
        await tester.pumpAndSettle();

        await backGesture(tester, 'startBackGesture', 0);
        await backGesture(tester, 'updateBackGestureProgress', 1);
        await tester.pump();
        await backGesture(tester, 'cancelBackGesture');
        await tester.pump();
        await frames(tester, 2);
        final caught = tester.getRect(find.byKey(surface));
        expect(caught.top, greaterThan(20));
        player.startDrag();
        await tester.pump();
        expect(
          tester.getRect(find.byKey(surface)).top,
          closeTo(caught.top, 0.5),
        );
        player.updateDrag(by(20), 800);
        await tester.pump();
        expect(
          tester.getRect(find.byKey(surface)).top,
          closeTo(caught.top + 20, 0.5),
        );
        player.cancelDrag();
        await tester.pumpAndSettle();
        expect(player.isCurrent, isTrue);
        expect(player.morphFrame, isNull);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a page dragged down rounds as it leaves and lands in the '
          'card', (tester) async {
        final navigator = await pumpApp(tester);
        // Held sideways, the player slides rather than shrinking by parts.
        tester.view.physicalSize = const Size(800, 400);
        await tester.pump();
        final player = cardRoute();
        navigator.currentState!.push(player);
        await tester.pumpAndSettle();
        const corners = ValueKey('player-slide-corners');
        double slideRadius() =>
            (tester.widget<ClipRRect>(find.byKey(corners)).borderRadius
                    as BorderRadius)
                .topLeft
                .x;
        expect(slideRadius(), 0);
        player.startDrag();
        player.updateDrag(by(8), 400);
        await tester.pump();
        // The corner follows the finger.
        expect(tester.getTopLeft(find.byKey(_sheet)).dy, closeTo(8, 0.01));
        expect(slideRadius(), closeTo(8, 0.01));
        player.updateDrag(by(300), 400);
        await tester.pump();
        expect(slideRadius(), 20);
        player.endDrag(DragEndDetails(primaryVelocity: 0), 400);
        await tester.pump();
        // The shrink keeps the corner the finger left and lands in the card.
        while (find.byKey(surface).evaluate().isNotEmpty) {
          if (_morphing(tester)) expect(radius(tester), closeTo(20, 0.01));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('reduced motion opens the card at once', (tester) async {
        final navigator = await pumpApp(tester);
        navigator.currentState!.push(
          _TestPlayerRoute(
            miniPlayerGeometry: () => (surface: card, artwork: cardArt),
            morph: const AppMotionSpec(Duration.zero, Curves.linear),
            miniPlayerCard: () => (radius: 20, fill: fill, coverRadius: 10),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(_morphing(tester), isFalse);
        expect(veil(tester), 0);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('reduced motion opens and closes at once', (tester) async {
      final navigator = await pumpApp(tester);
      navigator.currentState!.push(
        route(spec: const AppMotionSpec(Duration.zero, Curves.linear)),
      );
      await tester.pump();
      await tester.pump();
      expect(_morphing(tester), isFalse);
      expect(
        tester.getRect(find.byKey(_sheet)),
        const Rect.fromLTWH(0, 0, 400, 800),
      );
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_sheet), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final control in [false, true]) {
      testWidgets('a tap leaves the route at rest (control: $control)', (
        tester,
      ) async {
        final nav = (await pumpApp(tester)).currentState!;
        var taps = 0;
        const surface = ColoredBox(key: _sheet, color: Colors.black);
        final player = NowPlayingRoute(
          child: control
              ? GestureDetector(onTap: () => taps++, child: surface)
              : surface,
        );
        nav.push(player);
        await tester.pumpAndSettle();
        final changes = <AnimationStatus>[];
        player.animation!.addStatusListener(changes.add);
        final tap = await tester.startGesture(
          tester.getCenter(find.byKey(_sheet)),
        );
        await tester.pump(const Duration(milliseconds: 60));
        await tap.up();
        await tester.pumpAndSettle();
        expect(taps, control ? 1 : 0);
        expect(changes, isEmpty);
        expect(NowPlayingRoute.moving.value, isFalse);
      });
    }

    testWidgets('an interrupted downward drag restores the player', (
      tester,
    ) async {
      final nav = (await pumpApp(tester)).currentState!;
      final player = NowPlayingRoute(
        child: const ColoredBox(key: _sheet, color: Colors.black),
      );
      nav.push(player);
      await tester.pumpAndSettle();
      final finger = await tester.startGesture(const Offset(200, 200));
      await finger.moveBy(const Offset(0, 50));
      await tester.pump();
      await finger.moveBy(const Offset(0, 330));
      await tester.pump();
      expect(player.animation!.value, lessThan(.7));
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(find.byKey(_sheet), findsOneWidget);
      expect(player.animation!.value, 1);
      expect(NowPlayingRoute.moving.value, isFalse);
      await tester.drag(find.byKey(_sheet), const Offset(0, 340));
      await tester.pumpAndSettle();
      expect(find.byKey(_sheet), findsNothing);
    });

    testWidgets('opening Up Next during Back keeps the player open', (
      tester,
    ) async {
      final nav = (await pumpApp(tester)).currentState!;
      final opened = ValueNotifier(false);
      addTearDown(opened.dispose);
      final player = NowPlayingRoute(
        miniPlayerGeometry: () =>
            (surface: mini, artwork: const Rect.fromLTWH(12, 714, 44, 44)),
        morph: morph,
        child: ValueListenableBuilder(
          valueListenable: opened,
          builder: (_, active, child) => PopScope(
            canPop: !active,
            child: const ColoredBox(key: _sheet, color: Colors.black),
          ),
        ),
      );
      nav.push(player);
      await tester.pumpAndSettle();
      await backGesture(tester, 'startBackGesture', 0);
      await backGesture(tester, 'updateBackGestureProgress', .5);
      await tester.pump();
      expect(nav.userGestureInProgress, isTrue);
      expect(player.animation!.value, lessThan(1));
      opened.value = true;
      await tester.pump();
      await backGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(nav.userGestureInProgress, isFalse);
      expect(find.byKey(_sheet), findsOneWidget);
      expect(_morphing(tester), isFalse);
      expect(player.animation!.value, 1);
      opened.value = false;
      await tester.pumpAndSettle();
      await backGesture(tester, 'startBackGesture', 0);
      await backGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.byKey(_sheet), findsNothing);
    });

    testWidgets('predictive back previews the shrink, cancels and commits', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      navigator.currentState!.push(route());
      await tester.pumpAndSettle();

      await backGesture(tester, 'startBackGesture', 0);
      await backGesture(tester, 'updateBackGestureProgress', 0.5);
      await tester.pump();
      final half = tester.getRect(find.byKey(minimize));
      await backGesture(tester, 'updateBackGestureProgress', 1);
      await tester.pump();
      final full = tester.getRect(find.byKey(minimize));
      expect(half.top, greaterThan(0));
      expect(full.top, greaterThan(half.top));
      expect(full.top, lessThan(mini.top / 2));

      await backGesture(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(_morphing(tester), isFalse);
      expect(
        tester.getRect(find.byKey(_sheet)),
        const Rect.fromLTWH(0, 0, 400, 800),
      );

      await backGesture(tester, 'startBackGesture', 0);
      await backGesture(tester, 'updateBackGestureProgress', 0.6);
      await tester.pump();
      final released = tester.getRect(find.byKey(minimize));
      await backGesture(tester, 'commitBackGesture');
      await tester.pump();
      expect(
        tester.getRect(find.byKey(minimize)).top,
        closeTo(released.top, 1),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(
        tester.getRect(find.byKey(minimize)).top,
        greaterThan(released.top),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_sheet), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('removing a player mid-swipe releases the navigator', (
      tester,
    ) async {
      final key = await pumpApp(tester);
      final nav = key.currentState!;
      final player = route();
      nav.push(player);
      await tester.pumpAndSettle();
      await backGesture(tester, 'startBackGesture', 0);
      await backGesture(tester, 'updateBackGestureProgress', .5);
      await tester.pump();
      expect(nav.userGestureInProgress, isTrue);
      nav.removeRoute(player);
      await tester.pumpAndSettle();
      expect(nav.userGestureInProgress, isFalse);
      nav.push(route());
      await tester.pumpAndSettle();
      await backGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(nav.userGestureInProgress, isFalse);
      expect(find.byKey(_sheet), findsOneWidget);
    });

    testWidgets('cancelling back under a dialog restores the player cover', (
      tester,
    ) async {
      addTearDown(() => NowPlayingRoute.debugRestingCover = null);
      final key = await pumpApp(tester);
      final nav = key.currentState!;
      final player = route();
      nav.push(player);
      await tester.pumpAndSettle();
      player.readArtwork = () => (
        bounds: const Rect.fromLTWH(40, 80, 300, 300),
        child: const ColoredBox(color: Colors.red),
        fullBleed: false,
      );
      await backGesture(tester, 'startBackGesture', 0);
      await backGesture(tester, 'updateBackGestureProgress', .5);
      await tester.pump();
      expect(NowPlayingRoute.coverLanding.value, isTrue);
      showDialog<void>(
        context: nav.context,
        builder: (_) => const AlertDialog(title: Text('Dialog')),
      );
      await tester.pumpAndSettle();
      await backGesture(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(nav.userGestureInProgress, isFalse);
      expect(find.text('Dialog'), findsOneWidget);
      nav.pop();
      await tester.pumpAndSettle();
      expect(NowPlayingRoute.coverLanding.value, isFalse);
      expect(_morphing(tester), isFalse);
    });

    testWidgets('predictive back leaves a route above the player alone', (
      tester,
    ) async {
      final navigator = await pumpApp(tester);
      navigator.currentState!.push(route());
      await tester.pumpAndSettle();
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Text('Sheet')),
      );
      await tester.pumpAndSettle();
      await backGesture(tester, 'startBackGesture', 0);
      await backGesture(tester, 'updateBackGestureProgress', 0.5);
      await tester.pump();
      expect(_morphing(tester), isFalse);
      await backGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      // The system back closes the route on top, not the player.
      expect(find.text('Sheet'), findsNothing);
      expect(find.byKey(_sheet), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  for (final dismiss in [false, true]) {
    testWidgets('Player drag settles without a position jump (pop: $dismiss)', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const SizedBox()),
      );
      final route = _TestPlayerRoute();
      navigator.currentState!.push(route);
      await tester.pumpAndSettle();
      final height = tester.getSize(find.byKey(_sheet)).height;

      route.startDrag();
      route.updateDrag(
        DragUpdateDetails(
          globalPosition: Offset(0, height * 0.4),
          primaryDelta: height * 0.4,
          delta: Offset(0, height * 0.4),
        ),
        height,
      );
      await tester.pump();
      final releasedTop = tester.getTopLeft(find.byKey(_sheet)).dy;
      if (dismiss) {
        route.endDrag(DragEndDetails(primaryVelocity: 0), height);
      } else {
        route.cancelDrag();
      }
      await tester.pump();
      expect(
        tester.getTopLeft(find.byKey(_sheet)).dy,
        closeTo(releasedTop, 0.1),
      );

      var previousTop = releasedTop;
      for (var frame = 0; frame < 5; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final top = tester.getTopLeft(find.byKey(_sheet)).dy;
        expect(top, dismiss ? greaterThan(previousTop) : lessThan(previousTop));
        previousTop = top;
      }
      await tester.pumpAndSettle();
      if (dismiss) {
        expect(find.byKey(_sheet), findsNothing);
      } else {
        expect(tester.getTopLeft(find.byKey(_sheet)).dy, 0);
      }
      expect(tester.takeException(), isNull);
    });
  }

  group('a released drag keeps the finger\'s velocity', () {
    const mini = Rect.fromLTWH(20, 700, 360, 64);

    /// How far [surface] moved in the first frame after a drag of [drag]
    /// (a fraction of the page) is let go at [velocity] pixels a second.
    Future<double> firstFrameTravel(
      WidgetTester tester, {
      required ThemeData theme,
      required double drag,
      required double velocity,
      required Key surface,
      bool geometry = false,
    }) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: theme,
          home: const SizedBox(),
        ),
      );
      final route = _TestPlayerRoute(
        miniPlayerGeometry: geometry
            ? () =>
                  (surface: mini, artwork: const Rect.fromLTWH(28, 710, 44, 44))
            : null,
      );
      navigator.currentState!.push(route);
      await tester.pumpAndSettle();
      route.startDrag();
      route.updateDrag(
        DragUpdateDetails(
          globalPosition: Offset(0, 800 * drag),
          primaryDelta: 800 * drag,
          delta: Offset(0, 800 * drag),
        ),
        800,
      );
      await tester.pump();
      route.endDrag(
        DragEndDetails(
          velocity: Velocity(pixelsPerSecond: Offset(0, velocity)),
          primaryVelocity: velocity,
        ),
        800,
      );
      await tester.pump();
      final released = tester.getTopLeft(find.byKey(surface)).dy;
      await tester.pump(const Duration(milliseconds: 16));
      final travel = tester.getTopLeft(find.byKey(surface)).dy - released;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      return travel;
    }

    testWidgets('a Material page flung down closes faster than one let go', (
      tester,
    ) async {
      final still = await firstFrameTravel(
        tester,
        theme: AppTheme.light(),
        drag: 0.4,
        velocity: 0,
        surface: _sheet,
      );
      final flung = await firstFrameTravel(
        tester,
        theme: AppTheme.light(),
        drag: 0.4,
        velocity: 1500,
        surface: _sheet,
      );
      expect(still, greaterThan(0));
      // At 1500 px/s the finger covers 24 px in a 16 ms frame.
      expect(flung - still, greaterThan(12));
    });

    testWidgets('a page flung up settles open faster than one let go', (
      tester,
    ) async {
      for (final theme in [
        AppTheme.light(),
        MornyeTheme.build(Brightness.dark),
      ]) {
        final still = await firstFrameTravel(
          tester,
          theme: theme,
          drag: 0.2,
          velocity: 0,
          surface: _sheet,
        );
        final flung = await firstFrameTravel(
          tester,
          theme: theme,
          drag: 0.2,
          velocity: -1500,
          surface: _sheet,
        );
        expect(still, lessThan(0));
        expect(still - flung, greaterThan(12));
      }
    });

    testWidgets('the Mornye shrink starts from the finger\'s velocity', (
      tester,
    ) async {
      const minimize = _surface;
      final still = await firstFrameTravel(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        drag: 0.4,
        velocity: 0,
        surface: minimize,
        geometry: true,
      );
      final flung = await firstFrameTravel(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        drag: 0.4,
        velocity: 1500,
        surface: minimize,
        geometry: true,
      );
      expect(still, greaterThan(0));
      expect(flung - still, greaterThan(8));
    });

    testWidgets('reduced motion settles a let-go drag at once', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const SizedBox()),
      );
      final route = _TestPlayerRoute();
      navigator.currentState!.push(route);
      await tester.pumpAndSettle();
      route.startDrag();
      route.updateDrag(
        DragUpdateDetails(
          globalPosition: const Offset(0, 120),
          primaryDelta: 120,
          delta: const Offset(0, 120),
        ),
        600,
      );
      await tester.pump();
      route.endDrag(
        DragEndDetails(
          velocity: const Velocity(pixelsPerSecond: Offset(0, -900)),
          primaryVelocity: -900,
        ),
        600,
      );
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(_sheet)).dy, 0);
      expect(tester.takeException(), isNull);
    });
  });

  // Issue 918: back closed the player while a finger was still on it. The
  // finger's release then drove the popped route back on screen, and the
  // next drag down popped the page below, leaving nothing.
  for (final late in ['cancel', 'drag', 'release']) {
    testWidgets('a touch that ends after the player closed changes nothing '
        '($late)', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Text('Home')),
      );
      final route = _TestPlayerRoute();
      navigator.currentState!.push(route);
      await tester.pumpAndSettle();
      const height = 600.0;
      final down = DragUpdateDetails(
        globalPosition: const Offset(0, 300),
        primaryDelta: 300,
        delta: const Offset(0, 300),
      );
      if (late == 'release') {
        route.startDrag();
        route.updateDrag(down, height);
      }

      navigator.currentState!.pop();
      await tester.pump();
      switch (late) {
        case 'cancel':
          route.cancelDrag();
        case 'drag':
          route.startDrag();
          route.updateDrag(down, height);
          route.endDrag(DragEndDetails(primaryVelocity: 0), height);
        default:
          route.endDrag(DragEndDetails(primaryVelocity: 0), height);
      }
      await tester.pumpAndSettle();

      expect(find.byKey(_sheet), findsNothing);
      expect(find.text('Home'), findsOneWidget);
      expect(navigator.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a drag let go under another route does not pop that route', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('Home')),
    );
    final route = _TestPlayerRoute();
    navigator.currentState!.push(route);
    await tester.pumpAndSettle();
    route.startDrag();
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('Above')),
    );
    await tester.pumpAndSettle();
    route.endDrag(
      DragEndDetails(
        velocity: const Velocity(pixelsPerSecond: Offset(0, 2000)),
        primaryVelocity: 2000,
      ),
      600,
    );
    await tester.pumpAndSettle();
    expect(find.text('Above'), findsOneWidget);
    expect(route.isActive, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a moving player says so, and its landing cover too', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: MornyeTheme.build(Brightness.dark),
        home: const Text('Home'),
      ),
    );
    final route = _TestPlayerRoute(
      miniPlayerGeometry: () => (
        surface: const Rect.fromLTWH(16, 480, 300, 56),
        artwork: const Rect.fromLTWH(24, 488, 40, 40),
      ),
    );
    expect(NowPlayingRoute.moving.value, isFalse);
    navigator.currentState!.push(route);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(NowPlayingRoute.moving.value, isTrue);
    expect(NowPlayingRoute.coverLanding.value, isFalse);
    await tester.pumpAndSettle();
    expect(NowPlayingRoute.moving.value, isFalse);

    // A held drag keeps the page under the player a picture.
    route.startDrag();
    route.updateDrag(
      DragUpdateDetails(
        globalPosition: const Offset(0, 120),
        delta: const Offset(0, 120),
        primaryDelta: 120,
      ),
      600,
    );
    await tester.pump();
    expect(NowPlayingRoute.moving.value, isTrue);
    expect(NowPlayingRoute.coverLanding.value, isFalse);
    route.cancelDrag();
    await tester.pumpAndSettle();
    expect(NowPlayingRoute.moving.value, isFalse);

    route.readArtwork = () => (
      bounds: const Rect.fromLTWH(40, 80, 300, 300),
      child: const ColoredBox(color: Colors.red),
      fullBleed: false,
    );
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.byKey(const ValueKey('player-minimize-artwork')),
      findsOneWidget,
    );
    expect(NowPlayingRoute.moving.value, isTrue);
    expect(NowPlayingRoute.coverLanding.value, isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(_sheet), findsNothing);
    expect(NowPlayingRoute.moving.value, isFalse);
    expect(NowPlayingRoute.coverLanding.value, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Mornye cover rises out of the mini player onto where the '
      'player last drew its own', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => NowPlayingRoute.debugRestingCover = null);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: MornyeTheme.build(Brightness.dark),
        home: const Text('Home'),
      ),
    );
    const miniArt = Rect.fromLTWH(24, 688, 40, 40);
    const resting = Rect.fromLTWH(60, 120, 280, 280);
    var coverBuilds = 0;
    _TestPlayerRoute open() {
      final route = _TestPlayerRoute(
        miniPlayerGeometry: () =>
            (surface: const Rect.fromLTWH(16, 680, 368, 56), artwork: miniArt),
        morph: const AppMotionSpec(Duration(milliseconds: 350), Curves.easeOut),
        openingCover: (_) {
          coverBuilds++;
          return const ColoredBox(color: Colors.red);
        },
      );
      route.readArtwork = () => (
        bounds: resting,
        child: const ColoredBox(color: Colors.red),
        fullBleed: false,
      );
      navigator.currentState!.push(route);
      return route;
    }

    const rising = ValueKey('player-rising-cover');
    // The first opening has no resting cover to aim for.
    open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(rising), findsNothing);
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();

    final route = open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final rect = tester.getRect(find.byKey(rising));
    expect(rect.top, inExclusiveRange(resting.top, miniArt.top));
    expect(rect.width, inExclusiveRange(miniArt.width, resting.width));
    // The bar's and the page's own covers give way to it.
    expect(NowPlayingRoute.coverLanding.value, isTrue);
    expect(route.pageArtworkOpacity, 0);
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getRect(find.byKey(rising)).width, greaterThan(rect.width));
    expect(coverBuilds, 1);
    await tester.pumpAndSettle();
    expect(find.byKey(rising), findsNothing);
    expect(NowPlayingRoute.coverLanding.value, isFalse);
    expect(route.pageArtworkOpacity, 1);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Mornye player dragged shut lands past the mini player and '
      'returns; one closed without a drag stops on it', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => NowPlayingRoute.landingDip.value = 0);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: MornyeTheme.build(Brightness.dark),
        home: const SizedBox(),
      ),
    );

    /// The dips of one close, frame by frame, and where the surface ended.
    Future<List<double>> close({required bool dragged}) async {
      // The bar draws itself lower by the dip, as the app's does.
      final route = _TestPlayerRoute(
        miniPlayerGeometry: () => (
          surface: Rect.fromLTWH(
            20,
            700 + NowPlayingRoute.landingDip.value,
            360,
            64,
          ),
          artwork: Rect.fromLTWH(
            28,
            710 + NowPlayingRoute.landingDip.value,
            44,
            44,
          ),
        ),
      );
      navigator.currentState!.push(route);
      await tester.pumpAndSettle();
      if (dragged) {
        route.startDrag();
        route.updateDrag(
          DragUpdateDetails(
            globalPosition: const Offset(0, 320),
            primaryDelta: 320,
            delta: const Offset(0, 320),
          ),
          800,
        );
        await tester.pump();
        route.endDrag(
          DragEndDetails(velocity: Velocity.zero, primaryVelocity: 0),
          800,
        );
      } else {
        navigator.currentState!.pop();
      }
      await tester.pump();
      final dips = <double>[];
      while (find.byKey(_sheet).evaluate().isNotEmpty) {
        await tester.pump(const Duration(milliseconds: 16));
        final dip = NowPlayingRoute.landingDip.value;
        dips.add(dip);
        // The surface rides the bar while the bar is down.
        if (dip > 0) {
          expect(tester.getTopLeft(find.byKey(_surface)).dy, 700 + dip);
        }
        expect(dips.length, lessThan(200));
      }
      expect(NowPlayingRoute.landingDip.value, 0);
      return dips;
    }

    final plain = await close(dragged: false);
    expect(plain.every((dip) => dip == 0), isTrue);

    final dips = await close(dragged: true);
    final deepest = dips.reduce((a, b) => a > b ? a : b);
    expect(deepest, inInclusiveRange(4, 16));
    // Down once and back: it never dips a second time.
    final down = dips.indexWhere((dip) => dip > 0);
    final back = dips.indexWhere((dip) => dip == 0, down);
    expect(dips.skip(back).every((dip) => dip == 0), isTrue);
    // A fraction of a second, with no step a frame could show as a jump.
    expect((back - down) * 16, lessThan(450));
    for (var i = 1; i < dips.length; i++) {
      expect((dips[i] - dips[i - 1]).abs(), lessThan(4));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a closing player lands on a mini player that moved', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: MornyeTheme.build(Brightness.dark),
        home: const Text('Home'),
      ),
    );
    var drop = 0.0;
    final route = _TestPlayerRoute(
      miniPlayerGeometry: () => (
        surface: Rect.fromLTWH(16, 400 + drop, 300, 56),
        artwork: Rect.fromLTWH(24, 408 + drop, 40, 40),
      ),
    );
    navigator.currentState!.push(route);
    await tester.pumpAndSettle();
    route.readArtwork = () => (
      bounds: const Rect.fromLTWH(40, 80, 300, 300),
      child: const ColoredBox(color: Colors.red),
      fullBleed: false,
    );
    const cover = ValueKey('player-minimize-artwork');
    const surface = _surface;
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final before = tester.getRect(find.byKey(cover));

    // The page under it was scrolled and its bar moved the mini player.
    drop = 80;
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getRect(find.byKey(cover)).top, greaterThan(before.top));
    Rect? lastCover;
    Rect? lastSurface;
    for (var i = 0; i < 200 && find.byKey(cover).evaluate().isNotEmpty; i++) {
      lastCover = tester.getRect(find.byKey(cover));
      lastSurface = tester.getRect(find.byKey(surface));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(lastCover!.top, moreOrLessEquals(488, epsilon: 2));
    expect(lastCover.width, moreOrLessEquals(40, epsilon: 2));
    expect(lastSurface!.top, moreOrLessEquals(480, epsilon: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(_sheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a player closed without a cover of its own leaves the mini '
      'player\'s alone', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: MornyeTheme.build(Brightness.dark),
        home: const Text('Home'),
      ),
    );
    final route = _TestPlayerRoute(
      miniPlayerGeometry: () => (
        surface: const Rect.fromLTWH(16, 480, 300, 56),
        artwork: const Rect.fromLTWH(24, 488, 40, 40),
      ),
    );
    navigator.currentState!.push(route);
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('player-minimize-artwork')), findsNothing);
    expect(NowPlayingRoute.coverLanding.value, isFalse);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a full bleed cover comes in as its page fades out, and a '
      'card cover takes its page\'s place at once', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: MornyeTheme.build(Brightness.dark),
        home: const Text('Home'),
      ),
    );
    const cover = ValueKey('player-minimize-artwork');

    // The landing cover's opacity on each frame of a close.
    Future<List<double>> close({required bool fullBleed}) async {
      final route = _TestPlayerRoute(
        miniPlayerGeometry: () => (
          surface: const Rect.fromLTWH(16, 480, 300, 56),
          artwork: const Rect.fromLTWH(24, 488, 40, 40),
        ),
      );
      navigator.currentState!.push(route);
      await tester.pumpAndSettle();
      route.readArtwork = () => (
        bounds: const Rect.fromLTWH(0, 0, 360, 360),
        child: const ColoredBox(color: Colors.red),
        fullBleed: fullBleed,
      );
      navigator.currentState!.pop();
      await tester.pump();
      expect(route.pageArtworkOpacity, fullBleed ? 1 : 0);
      final seen = <double>[];
      for (var i = 0; i < 200 && find.byKey(cover).evaluate().isNotEmpty; i++) {
        final fades = find.descendant(
          of: find.byKey(cover),
          matching: find.byType(Opacity),
        );
        seen.add(
          fades.evaluate().isEmpty
              ? 1
              : tester.widget<Opacity>(fades.first).opacity,
        );
        // The page's own cover leaves as the copy comes in.
        if (fullBleed) {
          expect(route.pageArtworkOpacity, moreOrLessEquals(1 - seen.last));
        }
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      return seen;
    }

    final fullBleed = await close(fullBleed: true);
    // Nothing of it shows while the page, with its own cover, is solid.
    expect(fullBleed.first, 0);
    expect(fullBleed.last, 1);
    for (var i = 1; i < fullBleed.length; i++) {
      expect(fullBleed[i], greaterThanOrEqualTo(fullBleed[i - 1]));
    }
    expect(await close(fullBleed: false), everyElement(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the player page reads its route without rebuilding for a '
      'sheet', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    final builds = <ModalRoute<Object?>?>[];
    final route = NowPlayingRoute(
      child: Builder(
        builder: (context) {
          builds.add(NowPlayingRoute.routeOf(context));
          NowPlayingRoute.coverFlightOf(context);
          return const SizedBox.expand();
        },
      ),
    );
    navigator.currentState!.push(route);
    await tester.pumpAndSettle();
    expect(builds, [route]);

    navigator.currentState!.push(
      DialogRoute<void>(
        context: navigator.currentContext!,
        builder: (_) => const Text('Sheet'),
      ),
    );
    await tester.pumpAndSettle();
    expect(route.isCurrent, isFalse);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(route.isCurrent, isTrue);
    expect(builds, [route]);

    // Outside a player page it is the page's own route, as before.
    final other = <(NowPlayingRoute?, ModalRoute<Object?>?)>[];
    final page = MaterialPageRoute<void>(
      builder: (context) {
        other.add((
          NowPlayingRoute.maybeOf(context),
          NowPlayingRoute.routeOf(context),
        ));
        return const SizedBox();
      },
    );
    navigator.currentState!.push(page);
    await tester.pumpAndSettle();
    expect(other.last, (null, page));
    expect(tester.takeException(), isNull);
  });

  group('the page keeps its place through every motion', () {
    const mini = Rect.fromLTWH(16, 700, 368, 64);
    const morph = AppMotionSpec(Duration(milliseconds: 500), Curves.linear);

    Future<void> backGesture(
      WidgetTester tester,
      String method, [
      double? progress,
    ]) => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/backgesture',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(
          method,
          progress == null
              ? null
              : {
                  'touchOffset': [5.0, 400.0],
                  'progress': progress,
                  'swipeEdge': 0,
                },
        ),
      ),
      (_) {},
    );

    for (final mornye in [false, true]) {
      for (final close in ['button', 'drag', if (!mornye) 'back']) {
        testWidgets('opened and closed by $close (Mornye: $mornye)', (
          tester,
        ) async {
          tester.view.physicalSize = const Size(400, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final changes = ValueNotifier(0);
          addTearDown(changes.dispose);
          final navigator = GlobalKey<NavigatorState>();
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: navigator,
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              home: const SizedBox(),
            ),
          );
          final route = NowPlayingRoute(
            child: _DependencyProbe(changes),
            miniPlayerGeometry: () =>
                (surface: mini, artwork: const Rect.fromLTWH(24, 710, 44, 44)),
            morph: mornye ? null : morph,
          );
          navigator.currentState!.push(route);
          await tester.pump();
          await tester.pump();
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          if (!mornye) expect(_morphing(tester), isTrue);
          await tester.pumpAndSettle();
          expect(_morphing(tester), isFalse);
          expect(changes.value, 1);

          switch (close) {
            case 'button':
              navigator.currentState!.pop();
            case 'drag':
              route.startDrag();
              route.updateDrag(
                DragUpdateDetails(
                  globalPosition: const Offset(0, 320),
                  delta: const Offset(0, 320),
                  primaryDelta: 320,
                ),
                800,
              );
              await tester.pump();
              route.endDrag(DragEndDetails(primaryVelocity: 0), 800);
            case 'back':
              // A cancelled preview returns to the page, then one commits.
              await backGesture(tester, 'startBackGesture', 0);
              await backGesture(tester, 'updateBackGestureProgress', 0.5);
              await tester.pump();
              expect(_morphing(tester), isTrue);
              await backGesture(tester, 'cancelBackGesture');
              await tester.pumpAndSettle();
              expect(_morphing(tester), isFalse);
              await backGesture(tester, 'startBackGesture', 0);
              await backGesture(tester, 'updateBackGestureProgress', 0.6);
              await tester.pump();
              await backGesture(tester, 'commitBackGesture');
          }
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 16));
          expect(_morphing(tester), isTrue);
          await tester.pumpAndSettle();
          expect(find.byKey(_sheet), findsNothing);
          expect(changes.value, 1);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('a drag back up to fully open keeps following the finger', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    // The Material page eases its slide when no finger moves it.
    final route = _TestPlayerRoute(
      morph: const AppMotionSpec(Duration(milliseconds: 400), Curves.linear),
    );
    navigator.currentState!.push(route);
    await tester.pumpAndSettle();
    final height = tester.getSize(find.byKey(_sheet)).height;
    DragUpdateDetails by(double fraction) => DragUpdateDetails(
      globalPosition: Offset.zero,
      primaryDelta: height * fraction,
      delta: Offset(0, height * fraction),
    );

    route.startDrag();
    route.updateDrag(by(0.3), height);
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(_sheet)).dy, closeTo(height * 0.3, 1));
    // Back at the top the controller reports the open as finished.
    route.updateDrag(by(-0.3), height);
    await tester.pump();
    route.updateDrag(by(0.4), height);
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(_sheet)).dy, closeTo(height * 0.4, 1));
    route.cancelDrag();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Material handover bar rides the growing surface edge and clears at rest',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      const mini = Rect.fromLTWH(0, 700, 400, 64);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: AppTheme.light(),
          home: const SizedBox(),
        ),
      );
      NowPlayingRoute player({double from = 0}) => NowPlayingRoute(
        child: const SizedBox.expand(),
        initialOpenProgress: from,
        miniPlayerGeometry: () =>
            (surface: mini, artwork: const Rect.fromLTWH(12, 710, 44, 44)),
        miniPlayerHeader: (_) =>
            const SizedBox(key: ValueKey('handover-bar-content'), height: 64),
        morph: const AppMotionSpec(Duration(milliseconds: 400), Curves.linear),
      );
      final handover = find.byKey(const ValueKey('player-mini-handover'));

      // A tap opens over the real bar, which shows through the surface: a
      // copy on top would draw its lines twice.
      final tapped = player();
      navigator.currentState!.push(tapped);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(handover, findsNothing);
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(handover, findsNothing);
      await tester.pumpAndSettle();

      // A drag hands over a solid surface that already carries the copy.
      navigator.currentState!.push(player(from: 0.1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(handover, findsOneWidget);
      expect(
        tester
            .widget<Opacity>(
              find
                  .descendant(
                    of: find.byKey(_surface),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity,
        1,
      );
      final surfaceTop = tester.getRect(find.byKey(_surface)).top;
      expect(
        tester.getRect(handover).top,
        moreOrLessEquals(surfaceTop, epsilon: 1),
      );
      final opacity = tester.widget<Opacity>(handover).opacity;
      expect(opacity, greaterThan(0));
      expect(opacity, lessThan(1));

      await tester.pumpAndSettle();
      expect(handover, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'initialOpenProgress handoff continues from finger progress and velocity',
    (tester) async {
      Future<double> topAfter(double velocity) async {
        final navigator = GlobalKey<NavigatorState>();
        const mini = Rect.fromLTWH(0, 700, 400, 64);
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigator,
            theme: AppTheme.light(),
            home: const SizedBox(),
          ),
        );
        final route = NowPlayingRoute(
          child: const SizedBox.expand(),
          initialOpenProgress: 0.4,
          initialOpenVelocity: velocity,
          miniPlayerGeometry: () =>
              (surface: mini, artwork: const Rect.fromLTWH(12, 710, 44, 44)),
          morph: const AppMotionSpec(
            Duration(milliseconds: 400),
            Curves.linear,
          ),
        );
        navigator.currentState!.push(route);
        await tester.pump();
        await tester.pump();
        final startTop = tester.getRect(find.byKey(_surface)).top;
        // Starts already ~40% open from mini.top (700 -> ~420), never at 700.
        expect(startTop, lessThan(500));
        await tester.pump(const Duration(milliseconds: 50));
        final movedTop = tester.getRect(find.byKey(_surface)).top;
        var furthestTop = movedTop;
        for (var frame = 0; frame < 28; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          final top = tester.getRect(find.byKey(_surface)).top;
          if (top < furthestTop) furthestTop = top;
        }
        expect(
          furthestTop,
          lessThan(-1),
          reason: 'The Material spring passes its resting edge.',
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byKey(_surface)).top, 0);
        return movedTop;
      }

      final calmTop = await topAfter(0);
      final flungTop = await topAfter(4.0);
      expect(flungTop, lessThan(calmTop));
    },
  );
}
