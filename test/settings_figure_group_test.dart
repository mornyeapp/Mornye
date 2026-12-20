import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_library.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tablet = Size(1280, 800);
const _phone = Size(393, 852);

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

/// The group holding Gapless playback, its drawing and that row.
({Finder group, Rect drawing, Rect row}) _songChanges(WidgetTester tester) {
  final group = find
      .ancestor(
        of: find.text(_l10n.gaplessPlayback),
        matching: find.byType(SettingsGroup),
      )
      .first;
  final drawing = find
      .descendant(of: group, matching: find.byType(SettingsPreviewRow))
      .first;
  final row = find
      .ancestor(
        of: find.text(_l10n.gaplessPlayback),
        matching: find.byType(SettingsSwitchItem),
      )
      .first;
  return (
    group: group,
    drawing: tester.getRect(drawing),
    row: tester.getRect(row),
  );
}

/// The drawing heads the rows in their own group, edge to edge with them.
void _expectStacked(WidgetTester tester) {
  final (:group, :drawing, :row) = _songChanges(tester);
  expect(tester.widget<SettingsGroup>(group).connected, isTrue);
  expect(drawing.left, moreOrLessEquals(row.left));
  expect(drawing.width, moreOrLessEquals(row.width));
  expect(drawing.bottom, lessThanOrEqualTo(row.top + 0.5));
  expect(row.top - drawing.bottom, lessThan(8));
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('a wide page leads the rows with their drawing', (tester) async {
    await _pump(tester, size: _tablet);
    _expectStacked(tester);
    // The rows run the page's width, with no column left beside them.
    final row = _songChanges(tester).row;
    expect(row.width, greaterThan(_tablet.width / 2));
    final scrollable = tester.getRect(find.byType(Scrollable).first);
    expect(
      scrollable.right - row.right,
      moreOrLessEquals(row.left - scrollable.left, epsilon: 1),
    );
  });

  testWidgets('a portrait tablet at its own scale stacks it the same way', (
    tester,
  ) async {
    // 800 x 1280 at the automatic 120%.
    await _pump(tester, size: const Size(667, 1067));
    _expectStacked(tester);
    expect(_songChanges(tester).row.width, greaterThan(600));
  });

  testWidgets('a phone keeps the drawing above its rows', (tester) async {
    await _pump(tester, size: _phone);
    _expectStacked(tester);
  });

  testWidgets('Mornye keeps its own page without drawings', (tester) async {
    await _pump(tester, size: _tablet, mornye: true);
    expect(find.text(_l10n.gaplessPlayback), findsOneWidget);
    expect(find.byType(SettingsPreviewRow), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wide band holds a drawing to its cap, centred', (
    tester,
  ) async {
    Future<Rect> drawingAt(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: SettingsRevealGroup(
              children: [
                SettingsPreviewRow(child: SizedBox.expand(key: Key('bars'))),
                SettingsItem(icon: Icons.tune, title: 'First'),
              ],
            ),
          ),
        ),
      );
      return tester.getRect(find.byKey(const Key('bars')));
    }

    addTearDown(tester.view.reset);
    final wide = await drawingAt(const Size(1600, 900));
    final row = tester.getRect(find.byType(SettingsItem));
    expect(wide.width, settingsDrawingMaxWidth);
    expect(wide.center.dx, moreOrLessEquals(row.center.dx));
    // A phone's band is narrower than the cap: the drawing fills it.
    final phone = await drawingAt(_phone);
    final phoneRow = tester.getRect(find.byType(SettingsItem));
    expect(phone.width, lessThan(settingsDrawingMaxWidth));
    expect(phone.center.dx, moreOrLessEquals(phoneRow.center.dx));
    expect(phone.width, greaterThan(phoneRow.width - 48));
  });

  testWidgets('a wide band draws a mock-up larger, up to its height cap', (
    tester,
  ) async {
    Future<Rect> drawingAt(
      Size size, {
      bool mockup = true,
      double height = 100,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: SettingsRevealGroup(
              children: [
                SettingsPreviewRow(
                  height: height,
                  mockup: mockup,
                  child: const SizedBox.expand(key: Key('phone')),
                ),
                const SettingsItem(icon: Icons.tune, title: 'First'),
              ],
            ),
          ),
        ),
      );
      return tester.getRect(find.byKey(const Key('phone')));
    }

    addTearDown(tester.view.reset);
    // Drawn for a 336 band, scaled to the 720 cap: 720 / 336 of its size.
    final wide = await drawingAt(const Size(1600, 900));
    expect(wide.width, moreOrLessEquals(settingsDrawingMaxWidth));
    expect(wide.height, moreOrLessEquals(100 * 720 / 336));
    // A tall mock-up stops at 240, centred in the band.
    final tall = await drawingAt(const Size(1600, 900), height: 200);
    expect(tall.height, moreOrLessEquals(240));
    expect(tall.width, moreOrLessEquals(settingsDrawingMaxWidth));
    // Other drawings and phones keep the height they were given.
    expect((await drawingAt(const Size(1600, 900), mockup: false)).height, 100);
    expect((await drawingAt(_phone)).height, 100);
  });

  testWidgets('a lone phone keeps its size; its computer window grows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => debugDesktopPlatformOverride = null);
    Future<double> bandHeight() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: SettingsRevealGroup(
              children: [
                SettingsPreviewRow(
                  height: LibraryOpenViewPreview.height,
                  child: LibraryOpenViewPreview(view: 'songs'),
                ),
                SettingsItem(icon: Icons.tune, title: 'First'),
              ],
            ),
          ),
        ),
      );
      return tester.getRect(find.byType(LibraryOpenViewPreview)).height;
    }

    expect(await bandHeight(), LibraryOpenViewPreview.height);
    await tester.pumpWidget(const SizedBox());
    debugDesktopPlatformOverride = true;
    expect(await bandHeight(), greaterThan(LibraryOpenViewPreview.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a figure group leaves the row look to its group by default', (
    tester,
  ) async {
    tester.view.physicalSize = _tablet;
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

  testWidgets('a drawing in a reveal heads the rows only while it shows', (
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
    final drawing = tester.getRect(find.byType(SettingsPreviewRow));
    final first = tester.getRect(
      find.ancestor(
        of: find.text('First'),
        matching: find.byType(SettingsItem),
      ),
    );
    expect(drawing.width, moreOrLessEquals(first.width));
    expect(drawing.bottom, lessThanOrEqualTo(first.top + 0.5));
    expect(find.byType(SettingsGroup), findsOneWidget);

    // Hidden, the rows close up under the group's top.
    await tester.pumpWidget(group(false));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPreviewRow), findsNothing);
    expect(find.text('First'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
