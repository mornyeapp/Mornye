import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

void main() {
  Future<void> pumpRows(WidgetTester tester, {bool desktop = false}) async {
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
                    onTap: () => Navigator.of(context).push(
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

  testWidgets('a computer keeps the plain highlight', (tester) async {
    await pumpRows(tester, desktop: true);
    final theme = Theme.of(tester.element(find.text('row 2')));
    expect(theme.splashFactory, NoSplash.splashFactory);
  });
}
