import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/home_layout_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/settings_previews_appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

Future<void> _open(
  WidgetTester tester, {
  AppSettings settings = const AppSettings(),
  bool mornye = false,
  Size size = const Size(400, 1600),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
        playerUiEnabledProvider.overrideWithValue(true),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const HomeLayoutPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

HomePreview _preview(WidgetTester tester) =>
    tester.widget<HomePreview>(find.byType(HomePreview));

/// The sections the page lists, in order, as far as they are built.
List<HomeSection> _rows(WidgetTester tester) => [
  for (final element
      in find
          .byWidgetPredicate((widget) => widget.key is ValueKey<HomeSection>)
          .evaluate())
    (element.widget.key! as ValueKey<HomeSection>).value,
];

void main() {
  testWidgets('a phone draws Home in the order of the rows', (tester) async {
    await _open(
      tester,
      settings: AppSettings(
        homeLayout: const HomeLayout().withOrder([
          HomeSection.recentlyAdded,
          HomeSection.shortcuts,
        ]),
      ),
    );
    final order = _preview(tester).order;
    final rows = _rows(tester);
    expect(rows, isNotEmpty);
    expect(order.take(rows.length), rows);
    // Recently added now comes before Quick play, which ships ahead of it.
    expect(
      order.indexOf(HomeSection.recentlyAdded),
      lessThan(order.indexOf(HomeSection.quickPlay)),
    );
    expect(order.toSet().length, order.length);
  });

  testWidgets('a section switched off leaves the drawing', (tester) async {
    await _open(tester);
    final section = _rows(tester).first;
    expect(_preview(tester).shows(section), isTrue);
    await tester.tap(
      find.descendant(
        of: find.byKey(ValueKey(section)),
        matching: find.byType(AppSwitch),
      ),
    );
    await tester.pumpAndSettle();
    expect(_preview(tester).shows(section), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye and tablets keep the page without the drawing', (
    tester,
  ) async {
    await _open(tester, mornye: true);
    expect(find.byType(HomePreview, skipOffstage: false), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, size: const Size(800, 1200));
    expect(find.byType(HomePreview, skipOffstage: false), findsNothing);
  });
}
