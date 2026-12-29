import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/settings_group.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    List<String> titles, {
    bool mornye = true,
    bool still = false,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: child!,
      ),
      home: Material(
        child: CustomScrollView(
          slivers: settingsSectionSlivers(
            title: 'Section',
            children: [
              for (final title in titles)
                SettingsSwitchItem(
                  title: title,
                  value: title.startsWith('On'),
                  onChanged: (_) {},
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Finder row(String title) => find.widgetWithText(SettingsSwitchItem, title);
  double top(WidgetTester tester, String title) =>
      tester.getTopLeft(row(title)).dy;

  testWidgets('a row a Mornye page adds or leaves out moves the ones below', (
    tester,
  ) async {
    await show(tester, ['On first', 'Off last']);
    await tester.pumpAndSettle();
    final before = top(tester, 'Off last');
    final last = tester.state(
      find
          .descendant(
            of: row('Off last'),
            matching: find.byWidgetPredicate((w) => w is StatefulWidget),
          )
          .first,
    );

    await show(tester, ['On first', 'On middle', 'Off last']);
    expect(top(tester, 'Off last'), moreOrLessEquals(before, epsilon: 1));
    await tester.pump(const Duration(milliseconds: 100));
    final moving = top(tester, 'Off last');
    expect(moving, greaterThan(before));
    await tester.pumpAndSettle();
    final after = top(tester, 'Off last');
    expect(moving, lessThan(after));
    expect(last.mounted, isTrue);

    await show(tester, ['On first', 'Off last']);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(top(tester, 'Off last'), inExclusiveRange(before, after));
    // Back before it has left, it takes its own place again.
    await show(tester, ['On first', 'On middle', 'Off last']);
    await tester.pumpAndSettle();
    expect(row('On middle'), findsOneWidget);
    expect(top(tester, 'Off last'), after);

    await show(tester, ['On first', 'Off last']);
    await tester.pumpAndSettle();
    expect(row('On middle'), findsNothing);
    expect(top(tester, 'Off last'), before);
    expect(last.mounted, isTrue);
  });

  testWidgets('a new title changes the row in place', (tester) async {
    await show(tester, ['On first', 'Off last']);
    await tester.pumpAndSettle();
    final before = top(tester, 'Off last');
    await show(tester, ['On renamed', 'Off last']);
    expect(row('On first'), findsNothing);
    expect(top(tester, 'Off last'), before);
  });

  testWidgets('reduced motion shows and hides a row at once', (tester) async {
    await show(tester, ['On first'], still: true);
    await show(tester, ['On first', 'Off last'], still: true);
    final height = tester.getSize(row('Off last')).height;
    await tester.pumpAndSettle();
    expect(tester.getSize(row('Off last')).height, height);
    await show(tester, ['On first'], still: true);
    expect(row('Off last'), findsNothing);
  });
}
