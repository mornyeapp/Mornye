import 'package:flutter/rendering.dart' show RenderClipRRect;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/navigation_pill.dart';

const _tabs = [
  NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
  NavigationDestination(icon: Icon(Icons.library_music), label: 'Library'),
  NavigationDestination(icon: Icon(Icons.radio), label: 'Radio'),
  NavigationDestination(icon: Icon(Icons.store), label: 'Store'),
  NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
];

Widget _bar(
  ValueNotifier<int> index, {
  TextDirection direction = TextDirection.ltr,
  bool opens = false,
}) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 360,
        child: Directionality(
          textDirection: direction,
          child: ValueListenableBuilder<int>(
            valueListenable: index,
            builder: (context, value, _) => FloatingNavigationBar(
              opens: opens,
              destinations: _tabs,
              selectedIndex: value,
              onDestinationSelected: (value) => index.value = value,
              blur: false,
            ),
          ),
        ),
      ),
    ),
  ),
);

Finder _pill() => find.descendant(
  of: find.byType(FloatingNavigationBar),
  matching: find.byWidgetPredicate(
    (widget) => widget is DecoratedBox && widget.decoration is ShapeDecoration,
  ),
);

void main() {
  testWidgets('a tap begun during the bar opening survives the last frame', (
    tester,
  ) async {
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await tester.pumpWidget(_bar(index, opens: true));
    final length = AppMotion.materialPage.duration;
    await tester.pump(length * .8);
    final button = find.byIcon(Icons.library_music);
    final target = find.ancestor(of: button, matching: find.byType(InkWell));
    final before = tester.element(target);
    final finger = await tester.startGesture(tester.getCenter(button));
    await tester.pump(length * .25);
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    expect(index.value, 1);
    expect(tester.element(target), same(before));
  });

  testWidgets('the bar opens fully as soon as the motion budget drops', (
    tester,
  ) async {
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    final bar = _bar(index, opens: true);
    Future<void> show(MaterialMotionTier tier) =>
        tester.pumpWidget(MaterialMotionScope(tier: tier, child: bar));
    final opening = find.byWidgetPredicate(
      (widget) => widget is ClipRRect && widget.clipper is NavigationBarOpening,
    );
    await show(MaterialMotionTier.mid);
    await tester.pump(const Duration(milliseconds: 30));
    expect(opening, findsOneWidget);
    await show(MaterialMotionTier.low);
    expect(opening, findsNothing);
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    expect(index.value, 4);
  });

  testWidgets('a late first tick moves the pill by one display frame', (
    tester,
  ) async {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await tester.pumpWidget(_bar(index));
    await tester.pumpAndSettle();
    final start = tester.getRect(_pill());
    Future<Rect> firstFrame(Duration elapsed) async {
      index.value = 4;
      await tester.pump();
      await tester.pump(elapsed);
      return tester.getRect(_pill());
    }

    final onTime = await firstFrame(const Duration(microseconds: 8333));
    expect(onTime.right, greaterThan(start.right));
    await tester.pumpAndSettle();
    index.value = 0;
    await tester.pumpAndSettle();
    expect(await firstFrame(const Duration(milliseconds: 120)), onTime);
    await tester.pumpAndSettle();
  });

  testWidgets('a delayed frame does not throw the pill across the bar', (
    tester,
  ) async {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await tester.pumpWidget(_bar(index));
    await tester.pumpAndSettle();
    index.value = 4;
    await tester.pump();
    double x() => tester.getRect(_pill()).right;
    const tick = Duration(microseconds: 8333);
    for (var i = 0; i < 7; i++) {
      await tester.pump(tick);
    }
    final start = x();
    await tester.pump(tick);
    final before = x();
    await tester.pump(tick * 4);
    expect(x() - before, inExclusiveRange(0, 2 * (before - start)));
    await tester.pumpAndSettle();
  });

  testWidgets('a moving navigation pill keeps its touch and tooltip widgets', (
    tester,
  ) async {
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await tester.pumpWidget(_bar(index));
    await tester.pumpAndSettle();
    index.value = 4;
    await tester.pump();
    final before = tester.getRect(_pill());
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is Tooltip ||
          element.widget is ExpressivePressable ||
          element.widget is InkWell) {
        builds++;
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getRect(_pill()).left, greaterThan(before.left));
    expect(builds, 0);
    await tester.pumpAndSettle();
    expect(find.text('Search'), findsOneWidget);
  });

  testWidgets('switching tabs keeps the other destinations intact', (
    tester,
  ) async {
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await tester.pumpWidget(_bar(index));
    await tester.pumpAndSettle();
    final radio = find.ancestor(
      of: find.byIcon(Icons.radio),
      matching: find.byType(InkWell),
    );
    final ink = tester.widget<InkWell>(radio);
    for (final icon in [Icons.library_music, Icons.home]) {
      await tester.tap(find.byIcon(icon));
      await tester.pumpAndSettle();
      expect(tester.widget<InkWell>(radio), same(ink));
    }
    // A retained button still calls the latest selection handler.
    final replacement = ValueNotifier(0);
    addTearDown(replacement.dispose);
    await tester.pumpWidget(_bar(replacement));
    await tester.tap(radio);
    await tester.pumpAndSettle();
    expect(replacement.value, 2);
    expect(index.value, 0);
    expect(find.text('Radio'), findsOneWidget);
  });

  testWidgets('the moving pill leaves the bar surface painted', (tester) async {
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await tester.pumpWidget(_bar(index));
    await tester.pumpAndSettle();
    final clip = tester.renderObject<RenderClipRRect>(
      find.descendant(
        of: find.byType(FloatingChromeSurface),
        matching: find.byType(ClipRRect),
      ),
    );
    for (final icon in [Icons.library_music, Icons.home]) {
      await tester.tap(find.byIcon(icon));
      await tester.pump();
      final start = tester.getRect(_pill());
      final fill = clip.debugLayer!.firstChild;
      expect(fill, isNotNull);
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(clip.debugLayer!.firstChild, same(fill));
      }
      expect(tester.getRect(_pill()), isNot(start));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('settled labels stay still as the back of the pill lands', (
    tester,
  ) async {
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await tester.pumpWidget(_bar(index));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(FloatingNavigationBar));
    index.value = 4;
    await tester.pump();
    final duration = AppMotion.surface(context).duration;
    const frame = Duration(milliseconds: 16);
    for (var left = duration; left > Duration.zero; left -= frame) {
      await tester.pump(left < frame ? left : frame);
    }
    final start = tester.getRect(_pill());
    final target = find.ancestor(
      of: find.text('Search'),
      matching: find.byType(InkWell),
    );
    final ink = tester.widget<InkWell>(target);
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getRect(_pill()), isNot(start));
    expect(tester.widget<InkWell>(target), same(ink));
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion settles a moving pill on its destination', (
    tester,
  ) async {
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await tester.pumpWidget(_bar(index));
    await tester.pumpAndSettle();
    index.value = 4;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final moving = tester.getRect(_pill());
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    final stopped = tester.getRect(_pill());
    expect(stopped.left, greaterThan(moving.left));
    await tester.pumpAndSettle();
    expect(tester.getRect(_pill()), stopped);
    expect(find.text('Search'), findsOneWidget);
  });

  for (final direction in TextDirection.values) {
    testWidgets('a nearer pick keeps the edge facing it ahead ($direction)', (
      tester,
    ) async {
      final index = ValueNotifier(0);
      addTearDown(index.dispose);
      await tester.pumpWidget(_bar(index, direction: direction));
      await tester.pumpAndSettle();
      index.value = 4;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final partial = tester.getRect(_pill());
      // Store is before Search in the list, but still ahead of the pill.
      index.value = 3;
      await tester.pump();
      expect(tester.getRect(_pill()), partial);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final moving = tester.getRect(_pill());
      await tester.pumpAndSettle();
      final end = tester.getRect(_pill());
      final left = (moving.left - partial.left) / (end.left - partial.left);
      final right =
          (moving.right - partial.right) / (end.right - partial.right);
      expect(
        direction == TextDirection.ltr ? right : left,
        greaterThan(direction == TextDirection.ltr ? left : right),
      );
    });

    testWidgets('a quick return starts at the visible pill ($direction)', (
      tester,
    ) async {
      final index = ValueNotifier(0);
      addTearDown(index.dispose);
      await tester.pumpWidget(_bar(index, direction: direction));
      await tester.pumpAndSettle();
      final home = tester.getRect(_pill());
      await tester.tap(find.byIcon(Icons.search));
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final partial = tester.getRect(_pill());
      expect(partial, isNot(home));
      index.value = 0;
      await tester.pump();
      expect(tester.getRect(_pill()), partial);
      await tester.pumpAndSettle();
      expect(tester.getRect(_pill()), home);
      expect(find.text('Home'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.radio));
      await tester.pumpAndSettle();
      expect(index.value, 2);
      expect(find.text('Radio'), findsOneWidget);
    });
  }
}
