import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/theme_reveal.dart';

Future<ValueNotifier<Color>> _pump(
  WidgetTester tester, {
  bool still = false,
}) async {
  final color = ValueNotifier(Colors.white);
  addTearDown(color.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: ThemeReveal(child: child!),
      ),
      home: ValueListenableBuilder(
        valueListenable: color,
        builder: (context, value, _) => GestureDetector(
          onTap: () {
            ThemeReveal.from(context, const Offset(40, 40));
            color.value = Colors.black;
          },
          child: ColoredBox(color: value),
        ),
      ),
    ),
  );
  return color;
}

/// The old page, painted over the new one while the shape opens.
Finder get _before => find.descendant(
  of: find.byType(ThemeReveal),
  matching: find.byWidgetPredicate(
    (widget) => widget is AbsorbPointer && widget.child is CustomPaint,
  ),
);

void main() {
  testWidgets('the old page gives way to the new one, then is let go', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump();
    expect(ThemeReveal.isRunning.value, isTrue);
    expect(_before, findsOneWidget);
    await tester.pump(ThemeReveal.duration ~/ 2);
    expect(_before, findsOneWidget);
    await tester.pumpAndSettle();
    expect(ThemeReveal.isRunning.value, isFalse);
    expect(_before, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion changes the theme at once', (tester) async {
    final color = await _pump(tester, still: true);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump();
    expect(color.value, Colors.black);
    expect(ThemeReveal.isRunning.value, isFalse);
    expect(_before, findsNothing);
  });
}
