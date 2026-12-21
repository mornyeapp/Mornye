import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/animation_utils.dart';

void main() {
  Future<void> pumpRows(
    WidgetTester tester, {
    Size view = const Size(400, 900),
    Duration? staggerDelay,
  }) async {
    tester.view.physicalSize = view;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ListView(
            children: [
              for (var i = 0; i < 14; i++)
                StaggeredListItem(
                  index: i,
                  staggerDelay: staggerDelay,
                  child: SizedBox(height: 60, child: Text('row $i')),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The opacity row [index] is drawn with; null when it does not animate.
  double? opacity(WidgetTester tester, int index) {
    final fade = find.ancestor(
      of: find.text('row $index'),
      matching: find.byType(Opacity),
    );
    if (fade.evaluate().isEmpty) return null;
    return tester.widget<Opacity>(fade.first).opacity;
  }

  double rise(WidgetTester tester, int index) =>
      tester.getTopLeft(find.text('row $index')).dy - index * 60;

  testWidgets('a phone reveals a screenful within half a second', (
    tester,
  ) async {
    await pumpRows(tester);
    // The whole first screen takes part, the last rows starting together.
    expect(opacity(tester, 11), isNotNull);
    expect(opacity(tester, 12), isNull);
    await tester.pump(const Duration(milliseconds: 160));
    expect(opacity(tester, 5), closeTo(opacity(tester, 11)!, 1e-6));
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 12; i++) {
      expect(opacity(tester, i), 1, reason: 'row $i');
      // Standard spatial spring: no overshoot worth a pixel.
      expect(rise(tester, i), closeTo(0, 0.5), reason: 'row $i');
    }
    await tester.pumpAndSettle();
  });

  testWidgets('the rows rise without passing their place', (tester) async {
    await pumpRows(tester);
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 12));
      expect(rise(tester, 0), greaterThan(-0.5));
    }
  });

  testWidgets('the reveal follows the animation speed', (tester) async {
    addTearDown(() => MotionPace.speed = 1);
    MotionPace.speed = 0.5;
    await pumpRows(tester);
    await tester.pump(const Duration(milliseconds: 460));
    expect(opacity(tester, 11), lessThan(1));
    await tester.pumpAndSettle();
    expect(opacity(tester, 11), 1);
  });

  testWidgets('a list with its own stagger keeps it', (tester) async {
    await pumpRows(tester, staggerDelay: const Duration(milliseconds: 100));
    expect(opacity(tester, 10), isNull);
    await tester.pump(const Duration(milliseconds: 460));
    expect(opacity(tester, 9), lessThan(1));
    await tester.pumpAndSettle();
  });

  testWidgets('a Material tablet reveals its taller screenful the same way', (
    tester,
  ) async {
    await pumpRows(tester, view: const Size(800, 1200));
    // Rows past the phone's twelve rise too, with the last steps together.
    expect(opacity(tester, 13), isNotNull);
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(tester, 13), opacity(tester, 5));
    await tester.pumpAndSettle();
    expect(opacity(tester, 13), 1);
  });
}
