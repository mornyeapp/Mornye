import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/lyric_scroll_motion.dart';

void main() {
  testWidgets('a stagger moves six rows and their hit targets without builds', (
    tester,
  ) async {
    final clock = AnimationController(
      vsync: tester,
      duration: LyricScrollMotion.duration,
    );
    addTearDown(clock.dispose);
    var tapped = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            for (var row = 1; row <= 6; row++)
              LyricScrollMotion(
                progress: clock,
                distance: 80,
                rowsAfterFocus: row,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => tapped = row,
                  child: SizedBox.square(key: ValueKey(row), dimension: 40),
                ),
              ),
          ],
        ),
      ),
    );
    final last = find.byKey(const ValueKey(6));
    final rest = tester.getCenter(last);
    clock.forward();
    await tester.pump();
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is LyricScrollMotion ||
          element.findAncestorWidgetOfExactType<LyricScrollMotion>() != null) {
        builds++;
      }
    };
    try {
      for (var frame = 0; frame < 24; frame++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    final moving = tester.getCenter(last);
    expect(moving.dy, greaterThan(rest.dy + 40));
    await tester.tapAt(moving);
    expect(tapped, 6);
    expect(builds, 0);
    await tester.pumpAndSettle();
    expect(tester.getCenter(last), rest);
  });

  testWidgets(
    'later lyric rows trail earlier rows and settle to their layout',
    (tester) async {
      final clock = AnimationController(
        vsync: tester,
        duration: LyricScrollMotion.duration,
      );
      addTearDown(clock.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              for (final row in [1, 3])
                LyricScrollMotion(
                  progress: clock,
                  distance: 64,
                  rowsAfterFocus: row,
                  child: Text('Row $row'),
                ),
            ],
          ),
        ),
      );
      final first = tester.getTopLeft(find.text('Row 1')).dy;
      final third = tester.getTopLeft(find.text('Row 3')).dy;
      clock.forward();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      final firstLag = tester.getTopLeft(find.text('Row 1')).dy - first;
      final thirdLag = tester.getTopLeft(find.text('Row 3')).dy - third;
      expect(thirdLag, greaterThan(firstLag + 8));
      expect(thirdLag, greaterThan(0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Row 1')).dy, first);
      expect(tester.getTopLeft(find.text('Row 3')).dy, third);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reduced motion and the focused lyric never acquire visual lag', (
    tester,
  ) async {
    for (final reduced in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Column(
              children: [
                for (final row in [0, 3])
                  LyricScrollMotion(
                    progress: const AlwaysStoppedAnimation(0.3),
                    distance: 64,
                    rowsAfterFocus: row,
                    child: Text('Row $row'),
                  ),
              ],
            ),
          ),
        ),
      );
      double lag(int row) =>
          tester.getTopLeft(find.text('Row $row')).dy -
          tester
              .getTopLeft(
                find.ancestor(
                  of: find.text('Row $row'),
                  matching: find.byType(LyricScrollMotion),
                ),
              )
              .dy;
      expect(lag(0), 0);
      expect(lag(3), reduced ? isZero : greaterThan(0));
    }
  });
}
