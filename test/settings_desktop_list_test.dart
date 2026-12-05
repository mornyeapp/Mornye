import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/reorderable_priority_item.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';

/// A Settings page with one of each shared row.
class _Page extends StatelessWidget {
  const _Page();

  @override
  Widget build(BuildContext context) => MornyeSettingsTheme(
    child: Scaffold(
      body: ListView(
        children: [
          const SettingsSectionHeader(title: 'Example section'),
          SettingsGroup(
            children: [
              SettingsSwitchItem(
                title: 'Example switch',
                subtitle: 'Example note',
                value: true,
                onChanged: (_) {},
              ),
              SettingsSegmentedRow(
                icon: Icons.tune,
                title: 'Example choice',
                labels: const {'a': 'First', 'b': 'Second'},
                selected: 'a',
                onChanged: (_) {},
              ),
            ],
          ),
          SettingsChoiceGrid(
            children: [
              SettingsChoiceChip(
                label: 'Example chip',
                isSelected: true,
                onTap: () {},
              ),
              SettingsChoiceChip(
                label: 'Other chip',
                isSelected: false,
                onTap: () {},
              ),
            ],
          ),
          AppSlider(value: 0.5, onChanged: (_) {}),
          AppActionButton(
            onPressed: () {},
            icon: const Icon(Icons.add),
            label: const Text('Example action'),
          ),
          const SettingsInfoCard(
            icon: Icons.info_outline,
            message: 'Example message',
          ),
        ],
      ),
    ),
  );
}

Future<void> _pump(WidgetTester tester, {required bool desktop}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = const Size(900, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: MornyeTheme.build(Brightness.light),
        home: const _Page(),
      ),
    ),
  );
  await tester.pumpAndSettle(const Duration(milliseconds: 16));
}

void main() {
  testWidgets('a Mornye computer sets Settings rows in a gray group box', (
    tester,
  ) async {
    await _pump(tester, desktop: true);

    final title = tester.widget<Text>(find.text('Example switch'));
    final context = tester.element(find.text('Example switch'));
    expect(MornyeSettingsTheme.desktopList(context), isTrue);
    expect(
      (title.style ?? DefaultTextStyle.of(context).style).fontSize ??
          Theme.of(context).textTheme.bodyLarge!.fontSize,
      15,
    );
    expect(Theme.of(context).textTheme.bodyLarge!.fontSize, 15);
    expect(Theme.of(context).textTheme.titleLarge!.fontSize, 17);

    // Both rows sit in one rounded box, with a hairline only between them.
    final box = find.ancestor(
      of: find.text('Example switch'),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Material &&
            widget.color == MornyeSettingsTheme.desktopGroupColor(context),
      ),
    );
    expect(box, findsOneWidget);
    expect(
      find.descendant(of: box, matching: find.text('Example choice')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: box, matching: find.byType(Divider)),
      findsOneWidget,
    );
    final boxRect = tester.getRect(box);
    final page = tester.getRect(find.byType(ListView));
    expect(boxRect.left - page.left, MornyeSettingsTheme.desktopColumnEdge);
    expect(page.right - boxRect.right, MornyeSettingsTheme.desktopColumnEdge);

    // The switch is the desktop one.
    expect(
      tester.getSize(find.byType(AppSwitch)).height,
      AppSwitch.desktopHeight,
    );

    // The choice sits at the row's end, beside its title.
    final segments = find.byType(SettingsFormSegments);
    expect(segments, findsOneWidget);
    final choiceTitle = tester.getRect(find.text('Example choice'));
    final choice = tester.getRect(segments);
    expect(choice.left, greaterThan(choiceTitle.right));
    expect(choice.center.dy, closeTo(choiceTitle.center.dy, 6));

    // Chips are gray capsules that start at the row's leading edge.
    expect(find.byType(DesktopScopeCapsule), findsNWidgets(2));
    final first = tester.getRect(find.byType(DesktopScopeCapsule).first);
    final second = tester.getRect(find.byType(DesktopScopeCapsule).last);
    expect(second.left, closeTo(first.right + 8, 0.5));
    // Its own width: the test font draws each letter 12 wide.
    expect(first.width, lessThan(200));

    expect(find.byType(SettingsFormSlider), findsOneWidget);
    expect(
      find.widgetWithText(DesktopPushButton, 'Example action'),
      findsOneWidget,
    );

    // The note is plain text on the page.
    final note = find.ancestor(
      of: find.text('Example message'),
      matching: find.byType(DecoratedBox),
    );
    final card = find.descendant(
      of: find.byType(SettingsInfoCard),
      matching: note,
    );
    expect(card, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone keeps the grouped Settings look', (tester) async {
    await _pump(tester, desktop: false);

    final context = tester.element(find.text('Example switch'));
    expect(MornyeSettingsTheme.desktopList(context), isFalse);
    expect(
      tester.getSize(find.byType(AppSwitch)).height,
      greaterThan(AppSwitch.desktopHeight),
    );
    expect(find.byType(SettingsFormSegments), findsNothing);
    expect(find.byType(DesktopScopeCapsule), findsNothing);
    expect(find.byType(SettingsFormSlider), findsNothing);
    expect(find.byType(DesktopPushButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final desktop in [true, false]) {
    testWidgets(
      'an order row is ${desktop ? 'a group box row on a computer' : 'a card '
                'on a phone'}',
      (tester) async {
        debugDesktopPlatformOverride = desktop;
        addTearDown(() => debugDesktopPlatformOverride = null);
        tester.view.physicalSize = const Size(900, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: MornyeTheme.build(Brightness.light),
              home: MornyeSettingsTheme(
                child: Scaffold(
                  body: Builder(
                    builder: (context) => CustomScrollView(
                      slivers: [
                        SliverPriorityPadding(
                          sliver: SliverReorderableList(
                            proxyDecorator: priorityDragProxy(context),
                            itemCount: 2,
                            itemBuilder: (context, index) =>
                                ReorderablePriorityItem(
                                  key: ValueKey(index),
                                  index: index,
                                  isFirst: index == 0,
                                  isLast: index == 1,
                                  icon: Icons.extension,
                                  iconColor: Colors.blue,
                                  name: 'Example source ${index + 1}',
                                  subtitle: 'Example note',
                                ),
                            onReorderItem: (_, _) {},
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 16));

        final fills = find.descendant(
          of: find.byType(ReorderablePriorityItem),
          matching: find.byType(Material),
        );
        final rules = find.descendant(
          of: find.byType(ReorderablePriorityItem),
          matching: find.byType(Divider),
        );
        if (desktop) {
          // Each row is a slice of one gray box.
          expect(fills, findsNWidgets(2));
          // One hairline, between the two rows.
          expect(rules, findsOneWidget);
          // The column's edge, the row's padding and the number's slot.
          expect(tester.getTopLeft(find.text('Example source 1')).dx, 56);
        } else {
          expect(fills, findsNWidgets(2));
          expect(rules, findsNothing);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a panel push button is the capsule outside the form', (
    tester,
  ) async {
    Future<void> pump(Widget button) => tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.light),
        home: Scaffold(body: Center(child: button)),
      ),
    );

    await pump(SettingsFormPushButton(title: 'Example', onPressed: () {}));
    expect(find.byType(DesktopPushButton), findsOneWidget);
    expect(
      tester.getSize(find.byType(DesktopPushButton)).height,
      DesktopPushButton.height,
    );

    await pump(
      MornyeSettingsForm(
        child: SettingsFormPushButton(title: 'Example', onPressed: () {}),
      ),
    );
    expect(find.byType(DesktopPushButton), findsNothing);
    expect(tester.getSize(find.text('Example')).height, lessThan(22));
  });
}
