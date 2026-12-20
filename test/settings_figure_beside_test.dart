import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tablet = Size(1280, 800);
const _phone = Size(393, 852);
const _figure = ValueKey('settings-figure-beside');

final _l10n = lookupAppLocalizations(const Locale('en'));

/// Playback's Up next part, whose groups lead with a drawing.
Future<void> _pump(
  WidgetTester tester, {
  required Size size,
  bool mornye = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        locale: const Locale('en'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const PlaybackSettingsPage(
          section: PlaybackSettingsSection.upNext,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a drawing stands at the end of its rows on a wide page', (
    tester,
  ) async {
    await _pump(tester, size: _tablet);
    final figure = find.byKey(_figure).first;
    final row = find.text(_l10n.gaplessPlayback);
    expect(
      tester.getTopLeft(figure).dx,
      greaterThan(tester.getTopRight(row).dx),
    );
    // The drawing starts level with the group, not above or below it.
    final top = tester.getTopLeft(figure).dy;
    expect(top, lessThan(tester.getTopLeft(row).dy));
    expect(top, greaterThan(tester.getTopLeft(row).dy - 40));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a drawing is never shorter than the first row beside it', (
    tester,
  ) async {
    await _pump(tester, size: _tablet);
    // The transition bars are shorter than Gapless playback's row.
    final figure = tester.getRect(find.byKey(_figure).first);
    final row = tester.getRect(
      find
          .ancestor(
            of: find.text(_l10n.gaplessPlayback),
            matching: find.byType(SettingsSwitchItem),
          )
          .first,
    );
    expect(figure.top, moreOrLessEquals(row.top));
    expect(figure.height, greaterThanOrEqualTo(row.height - 0.5));
  });

  testWidgets('a portrait tablet at its own scale keeps it beside', (
    tester,
  ) async {
    // 800 x 1280 at the automatic 120%: rows near a phone's width remain.
    await _pump(tester, size: const Size(667, 1067));
    final figure = find.byKey(_figure).first;
    expect(tester.getSize(figure).width, greaterThanOrEqualTo(260));
    final row = find
        .ancestor(
          of: find.text(_l10n.gaplessPlayback),
          matching: find.byType(SettingsSwitchItem),
        )
        .first;
    expect(tester.getSize(row).width, greaterThan(340));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a group narrower than that keeps the drawing on top', (
    tester,
  ) async {
    await _pump(tester, size: const Size(600, 960));
    expect(find.byKey(_figure), findsNothing);
  });

  testWidgets('a phone keeps the drawing above its rows', (tester) async {
    await _pump(tester, size: _phone);
    expect(find.byKey(_figure), findsNothing);
  });

  testWidgets('Mornye never sets a drawing beside its rows', (tester) async {
    await _pump(tester, size: _tablet, mornye: true);
    expect(find.byKey(_figure), findsNothing);
  });

  testWidgets('a figure group leaves the row look to its group by default', (
    tester,
  ) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: SettingsFigureGroup(
            children: [
              SettingsPreviewRow(child: SizedBox()),
              SettingsItem(icon: Icons.tune, title: 'First'),
            ],
          ),
        ),
      ),
    );
    expect(
      tester.widget<SettingsGroup>(find.byType(SettingsGroup)).connected,
      isNull,
    );
  });

  testWidgets('a drawing in a reveal stands beside only while it shows', (
    tester,
  ) async {
    tester.view.physicalSize = _tablet;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget group(bool visible) => MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: SettingsRevealGroup(
          children: [
            SettingsReveal(
              visible: visible,
              child: const SettingsPreviewRow(height: 80, child: SizedBox()),
            ),
            const SettingsItem(icon: Icons.tune, title: 'First'),
            const SettingsItem(icon: Icons.tune, title: 'Second'),
          ],
        ),
      ),
    );
    await tester.pumpWidget(group(true));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(_figure),
        matching: find.byType(SettingsPreviewRow),
      ),
      findsOneWidget,
    );

    // Hidden, no row takes the drawing's place.
    await tester.pumpWidget(group(false));
    await tester.pumpAndSettle();
    expect(find.byKey(_figure), findsNothing);
    expect(find.text('First'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
