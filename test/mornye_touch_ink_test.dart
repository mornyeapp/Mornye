import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

import 'support/painted_objects.dart';

class _DraggedPage extends MaterialPageRoute<void> {
  _DraggedPage() : super(builder: (_) => const Scaffold(body: Text('page')));

  void show(double portion) => controller!.value = portion;
}

void main() {
  Future<void> pumpRows(
    WidgetTester tester, {
    bool desktop = false,
    VoidCallback? onTap,
  }) async {
    debugDesktopPlatformOverride = desktop;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: ListView(
            children: [
              for (var row = 0; row < 30; row++)
                Builder(
                  builder: (context) => InkWell(
                    onTap:
                        onTap ??
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const Scaffold(body: Text('page')),
                          ),
                        ),
                    child: SizedBox(height: 56, child: Text('row $row')),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// How strongly the row under the finger is lit, 0 when nothing is drawn.
  double light(WidgetTester tester) {
    var alpha = 0.0;
    final material = Material.of(
      tester.element(find.text('row 2', skipOffstage: false)),
    );
    expect(
      material as RenderObject,
      paints..everything((method, arguments) {
        if (method == #drawRRect) alpha = (arguments[1] as Paint).color.a;
        return true;
      }),
    );
    return alpha;
  }

  testWidgets('a row is lit whole the moment a finger lands', (tester) async {
    await pumpRows(tester);
    expect(light(tester), 0);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('row 2')),
    );
    await tester.pump(const Duration(milliseconds: 110));
    expect(light(tester), closeTo(0.10, 0.005));
    await finger.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('a scroll that takes the finger clears the row', (tester) async {
    await pumpRows(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('row 2')),
    );
    await tester.pump(const Duration(milliseconds: 110));
    expect(light(tester), greaterThan(0));
    await finger.moveBy(const Offset(0, -30));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(light(tester), 0);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a row stays lit under its page and fades as it leaves', (
    tester,
  ) async {
    await pumpRows(tester);
    await tester.tap(find.text('row 2'));
    await tester.pumpAndSettle();
    expect(find.text('page'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final leaving = light(tester);
    expect(leaving, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 120));
    expect(light(tester), lessThan(leaving));
    await tester.pumpAndSettle();
    expect(light(tester), 0);
  });

  testWidgets('Back during the push fades the row from its visible strength', (
    tester,
  ) async {
    await pumpRows(tester);
    await tester.tap(find.text('row 2'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 94));
    final held = light(tester);
    expect(held, closeTo(.1, .005));
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    expect(light(tester), closeTo(held, .001));
    var last = held;
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(microseconds: 8333));
      final strength = light(tester);
      expect(strength, lessThan(last));
      expect(strength, greaterThan(0));
      last = strength;
    }
    await tester.pumpAndSettle();
    expect(light(tester), 0);
    await tester.tap(find.text('row 2'));
    await tester.pumpAndSettle();
    expect(find.text('page'), findsOneWidget);
  });

  testWidgets('a cancelled Back retraces the light under the page', (
    tester,
  ) async {
    final page = _DraggedPage();
    final nav = find.byType(Navigator);
    await pumpRows(
      tester,
      onTap: () => tester.state<NavigatorState>(nav).push(page),
    );
    await tester.tap(find.text('row 2'));
    await tester.pumpAndSettle();
    for (final portion in [.85, .5, .25, .5, .85, 1.0]) {
      page.show(portion);
      await tester.pump(const Duration(microseconds: 8333));
      expect(light(tester), closeTo(.1 * portion, .001));
    }
    tester.state<NavigatorState>(nav).pop();
    await tester.pumpAndSettle();
    expect(light(tester), 0);
  });

  testWidgets('a late push cannot light a fading row a second time', (
    tester,
  ) async {
    await pumpRows(tester, onTap: () {});
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    await tester.tap(find.text('row 2'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final before = light(tester);
    expect(before, inExclusiveRange(0, .1));
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('page')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(light(tester), closeTo(before, .001));
    await tester.pumpAndSettle();
    nav.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(light(tester), inExclusiveRange(0, before));
    await tester.pumpAndSettle();
    expect(light(tester), 0);
  });

  testWidgets('a covered row does not repaint while its light stays still', (
    tester,
  ) async {
    await pumpRows(tester);
    final row = find.text('row 2');
    final ink = Material.of(tester.element(row)) as RenderObject;
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final paints = await paintedObjects(() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
    });
    expect(paints.where((object) => object == ink).length, 0);
    await tester.pumpAndSettle();
  });

  testWidgets('a computer keeps the plain highlight', (tester) async {
    await pumpRows(tester, desktop: true);
    final theme = Theme.of(tester.element(find.text('row 2')));
    expect(theme.splashFactory, NoSplash.splashFactory);
  });
}
