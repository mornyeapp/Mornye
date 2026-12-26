import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/connected_tabs.dart';
import 'package:mornye/widgets/expressive_pressable.dart';

void main() {
  for (final direction in TextDirection.values) {
    Future<ValueNotifier<String>> open(
      WidgetTester tester,
      double width,
    ) async {
      final view = tester.view;
      view.devicePixelRatio = 1;
      view.physicalSize = Size(width, 420);
      addTearDown(view.reset);
      final selected = ValueNotifier('First');
      addTearDown(selected.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Directionality(
              textDirection: direction,
              child: ValueListenableBuilder(
                valueListenable: selected,
                builder: (_, value, _) => ConnectedTabs<String>(
                  tabs: const ['First', 'Second', 'Third', 'Fourth'],
                  selected: value,
                  label: (name) => name,
                  onSelected: (name) => selected.value = name,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return selected;
    }

    testWidgets('the last pick wins before the first tick ($direction)', (
      tester,
    ) async {
      final selected = await open(tester, 185);
      final first = find.text('First');
      final start = tester.getCenter(first);
      selected.value = 'Fourth';
      await tester.pump();
      selected.value = 'First';
      await tester.pump();
      await tester.pumpAndSettle();
      expect(tester.getCenter(first), start);
    });

    testWidgets('Reduce Motion settles a moving strip ($direction)', (
      tester,
    ) async {
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final selected = await open(tester, 185);
      final fourth = find.text('Fourth');
      selected.value = 'Fourth';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      final strip = tester.getRect(find.byType(ConnectedTabs<String>));
      expect(strip.contains(tester.getCenter(fourth)), isFalse);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      await tester.pump();
      await tester.pump();
      final settled = tester.getCenter(fourth);
      expect(strip.contains(settled), isTrue);
      await tester.pumpAndSettle();
      expect(tester.getCenter(fourth), settled);
    });

    testWidgets('a drag takes the strip out of its reveal ($direction)', (
      tester,
    ) async {
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final selected = await open(tester, 185);
      selected.value = 'Fourth';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      final strip = find.byType(ConnectedTabs<String>);
      final finger = await tester.startGesture(tester.getCenter(strip));
      final drag = Offset(direction == TextDirection.ltr ? -38 : 38, 0);
      await finger.moveBy(drag);
      await tester.pump();
      await finger.moveBy(drag);
      await tester.pump();
      final last = find.text('Fourth');
      final before = tester.getCenter(last);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      await tester.pump();
      await tester.pump();
      expect(tester.getCenter(last), before);
      await finger.moveBy(drag);
      await tester.pump();
      expect(tester.getCenter(last).dx, closeTo(before.dx + drag.dx, .01));
      await finger.up();
      await tester.pumpAndSettle();
    });

    testWidgets(
      'revealing a clipped tab keeps its neighbour tappable ($direction)',
      (tester) async {
        final view = tester.view;
        final selected = await open(tester, 800);
        final third = find.byType(ExpressivePressable).at(2);
        final x = tester.getCenter(third).dx;
        view.physicalSize = Size(
          direction == TextDirection.ltr ? x : 800 - x,
          420,
        );
        await tester.pump();
        final strip = tester.getRect(find.byType(ConnectedTabs<String>));
        final exposed = strip.intersect(tester.getRect(third));
        expect(exposed.width, inExclusiveRange(0, tester.getSize(third).width));
        await tester.tapAt(exposed.center);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(selected.value, 'Third');
        await tester.tap(find.text('Second'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(selected.value, 'Second');
        await tester.tapAt(strip.intersect(tester.getRect(third)).center);
        await tester.pumpAndSettle();
        expect(selected.value, 'Third');
        final revealed = tester.getRect(third);
        expect(revealed.left, greaterThanOrEqualTo(strip.left - .01));
        expect(revealed.right, lessThanOrEqualTo(strip.right + .01));
      },
    );
  }
}
