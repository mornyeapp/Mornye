import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/nav_destination_icons.dart';

void main() {
  Future<void> pumpIcon(
    WidgetTester tester, {
    bool mornye = false,
    bool reduced = false,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: const Center(child: BouncingIcon(child: Icon(Icons.home))),
      ),
    ),
  );

  double scale(WidgetTester tester) => tester
      .widget<ScaleTransition>(
        find.descendant(
          of: find.byType(BouncingIcon),
          matching: find.byType(ScaleTransition),
        ),
      )
      .scale
      .value;

  testWidgets('Material springs the selected icon in past its size', (
    tester,
  ) async {
    await pumpIcon(tester);
    expect(scale(tester), closeTo(0.1, 0.001));
    var largest = 0.0;
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (scale(tester) > largest) largest = scale(tester);
    }
    // The expressive spatial spring overshoots by itself, then lands.
    expect(largest, greaterThan(1.01));
    await tester.pumpAndSettle();
    expect(scale(tester), 1);
  });

  testWidgets('a late icon tick keeps pace with the selected pill', (
    tester,
  ) async {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    Future<double> firstStep(Duration elapsed) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpIcon(tester);
      await tester.pump();
      await tester.pump(elapsed);
      return scale(tester);
    }

    final regular = await firstStep(const Duration(microseconds: 8333));
    expect(regular, inExclusiveRange(0.1, 1));
    expect(await firstStep(const Duration(milliseconds: 90)), regular);
    const tick = Duration(microseconds: 8333);
    for (var i = 0; i < 7; i++) {
      await tester.pump(tick);
    }
    final start = scale(tester);
    await tester.pump(tick);
    final before = scale(tester);
    await tester.pump(tick * 4);
    expect(scale(tester) - before, inExclusiveRange(0, 2 * (before - start)));
    await tester.pumpAndSettle();
    expect(scale(tester), 1);
  });

  testWidgets('reduced motion finishes an icon already springing in', (
    tester,
  ) async {
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ValueListenableBuilder<bool>(
          valueListenable: reduced,
          child: const Center(child: BouncingIcon(child: Icon(Icons.home))),
          builder: (_, value, child) => MediaQuery(
            data: MediaQueryData(disableAnimations: value),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(scale(tester), inExclusiveRange(0.1, 1));
    reduced.value = true;
    await tester.pump();
    expect(scale(tester), 1);
    expect(tester.binding.transientCallbackCount, 0);
    reduced.value = false;
    await tester.pump();
    expect(scale(tester), 1);
  });

  for (final mornye in [true, false]) {
    testWidgets(
      '${mornye ? 'Mornye' : 'Reduced motion'} shows the selected icon at '
      'rest',
      (tester) async {
        await pumpIcon(tester, mornye: mornye, reduced: !mornye);
        expect(scale(tester), 1);
        expect(tester.binding.transientCallbackCount, 0);
      },
    );
  }
}
