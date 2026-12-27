import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/appearance_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/selection_buttons_page.dart';
import 'package:mornye/services/frame_boost.dart';
import 'package:mornye/theme/dynamic_color_wrapper.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/desktop/desktop_window_controls.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/settings_part_page.dart';

/// [part] of Settings, or the whole Appearance page in the Mornye style.
Future<ProviderContainer> _open(
  WidgetTester tester, {
  SettingsPart part = SettingsPart.theme,
  Map<String, Object> prefs = const {},
  String? search,
  bool boost = false,
  Size size = const Size(390, 1000),
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final stored = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialThemeSettingsProvider.overrideWithValue(
          loadBootstrapThemeSettings(stored),
        ),
        frameBoostSupportedProvider.overrideWithValue(boost),
      ],
      child: DynamicColorWrapper(
        builder: (light, dark, mode) => MaterialApp(
          theme: light,
          darkTheme: dark,
          themeMode: mode,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: prefs[kThemeStyleKey] == 'mornye'
              ? const MornyeSettingsTheme(child: AppearanceSettingsPage())
              : SettingsPartPage(part, target: search),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(AppearanceSettingsPage)),
  );
}

Future<void> _show(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _show(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// A segment of a segmented control, not a word drawn elsewhere.
Finder _segment(String label) => find
    .descendant(
      of: find.byWidgetPredicate((widget) => widget is SettingsSegmentedChoice),
      matching: find.text(label),
    )
    .first;

const _advancedKey = ValueKey('settings-advanced');
final _palette = find.byWidgetPredicate(
  (widget) => '${widget.runtimeType}' == '_ColorPalettePicker',
  skipOffstage: false,
);

Finder _row(String title) => find.text(title, skipOffstage: false);

final _l10n = lookupAppLocalizations(const Locale('en'));

/// Every option of each part, as a Material phone in the dark shows it.
const _themeRows = [
  'Material',
  'Mornye',
  'AMOLED Dark',
  'Dynamic Color',
  'App Language',
];
const _layoutRows = [
  'Interface size',
  'Hide status bar',
  'Library view',
  'Buttons when selecting',
  'Continue listening',
  'Recommended for you',
  'Edit Home',
];
const _textMotionRows = [
  'Use system font',
  'Custom font',
  'Hero animations',
  'Animation speed',
  'Always use blur effects',
];
const _rows = {
  SettingsPart.theme: _themeRows,
  SettingsPart.layout: _layoutRows,
  SettingsPart.text: _textMotionRows,
};

void main() {
  testWidgets('theme choices restyle the page itself', (tester) async {
    final container = await _open(tester);
    // Pure black only matters in the dark.
    expect(_row('AMOLED Dark'), findsNothing);

    await _tap(tester, _segment('Dark'));
    expect(container.read(themeProvider).themeMode, ThemeMode.dark);
    await _tap(tester, find.text('AMOLED Dark'));
    expect(container.read(themeProvider).useAmoled, isTrue);

    await _tap(tester, _segment('Light'));
    expect(container.read(themeProvider).themeMode, ThemeMode.light);
    expect(_row('AMOLED Dark'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('softer background follows Material light mode and persists', (
    tester,
  ) async {
    final container = await _open(tester);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final label = _l10n.appearanceSoftLightBackground;
    ColorScheme scheme() => Theme.of(
      tester.element(find.byType(AppearanceSettingsPage)),
    ).colorScheme;
    final normal = scheme();
    expect(container.read(themeProvider).softLightBackground, isFalse);
    await _tap(tester, find.text(label));
    final soft = scheme();
    expect(
      soft.surface.computeLuminance(),
      lessThan(normal.surface.computeLuminance()),
    );
    final stored = await SharedPreferences.getInstance();
    expect(loadBootstrapThemeSettings(stored).softLightBackground, isTrue);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(_row(label), findsNothing);
    expect(_row('AMOLED Dark'), findsOneWidget);
    await _tap(tester, _segment('Light'));
    expect(scheme(), soft);
    await _tap(tester, find.text(label));
    expect(scheme(), normal);
    expect(loadBootstrapThemeSettings(stored).softLightBackground, isFalse);
  });

  test('softer background is searchable only for Material', () {
    final label = _l10n.appearanceSoftLightBackground;
    for (final mornye in [false, true]) {
      final entries = SettingsSearchCatalog(_l10n, mornye: mornye).appearance;
      expect(entries.any((item) => item.targetLabel == label), !mornye);
    }
  });

  testWidgets('the palette shows in place while Dynamic Color is off', (
    tester,
  ) async {
    await _open(tester);
    expect(_palette, findsNothing);
    await _tap(tester, find.text('Dynamic Color'));
    expect(_palette, findsOneWidget);
    final group = find.ancestor(
      of: find.text('Dynamic Color'),
      matching: find.byType(SettingsGroup),
    );
    expect(find.descendant(of: group, matching: _palette), findsOneWidget);
    await _tap(tester, find.text('Dynamic Color'));
    expect(_palette, findsNothing);
  });

  for (final MapEntry(key: part, value: rows) in _rows.entries) {
    testWidgets('${part.name} shows every option without an expander', (
      tester,
    ) async {
      await _open(tester, part: part, prefs: {kThemeModeKey: 'dark'});
      expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
      for (final title in rows) {
        await _show(tester, find.text(title));
      }
      for (final other in _rows.keys) {
        if (other == part) continue;
        for (final title in _rows[other]!) {
          expect(_row(title), findsNothing, reason: title);
        }
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('${part.name} fits a small phone with large text', (
      tester,
    ) async {
      // A 360 dp phone at 130% lays the page out in about 277 dp.
      await _open(
        tester,
        part: part,
        prefs: {kThemeModeKey: 'dark', kUseDynamicColorKey: false},
        size: const Size(277, 800),
        textScale: 1.3,
      );
      for (final title in rows) {
        await _show(tester, find.text(title));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('${part.name} shows the same options on a tablet', (
      tester,
    ) async {
      await _open(
        tester,
        part: part,
        prefs: {kThemeModeKey: 'dark'},
        size: const Size(800, 1200),
      );
      expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
      for (final title in rows) {
        await _show(tester, find.text(title));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('interface size, the status bar and Library view are kept', (
    tester,
  ) async {
    final container = await _open(tester, part: SettingsPart.layout);
    // The app takes the size when the slider is let go.
    final slider = find.byKey(const ValueKey('interface-size-slider'));
    await _show(tester, slider);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    for (var step = 0; step < 6; step++) {
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    expect(container.read(settingsProvider).interfaceScale, 1);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).interfaceScale, greaterThan(1));

    await _tap(tester, find.text('Hide status bar'));
    expect(container.read(settingsProvider).hideStatusBar, isTrue);

    expect(container.read(settingsProvider).historyViewMode, 'grid');
    await _tap(tester, _segment('List'));
    expect(container.read(settingsProvider).historyViewMode, 'list');
  });

  testWidgets('the Library group opens the selection bar buttons', (
    tester,
  ) async {
    await _open(tester, part: SettingsPart.layout);
    final row = find.byKey(const ValueKey('selection-buttons'));
    // It joins the Library's group, under the view choice.
    final library = find.ancestor(
      of: find.text('Library view'),
      matching: find.byType(SettingsRevealGroup),
    );
    expect(find.descendant(of: library, matching: row), findsOneWidget);
    await _tap(tester, row);
    expect(find.byType(SelectionButtonsPage), findsOneWidget);
    // No bar to draw from here: the list's own first rows.
    expect(
      tester
          .widget<SelectionButtonsPage>(find.byType(SelectionButtonsPage))
          .offered,
      isNull,
    );
    expect(find.text(_l10n.selectionButtonsNotHere), findsNothing);
    expect(find.byType(SelectionBarDrawing), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Home switches are kept', (tester) async {
    final container = await _open(tester, part: SettingsPart.layout);
    expect(container.read(settingsProvider).homeRecommendations, isTrue);
    await _tap(tester, find.text('Recommended for you'));
    expect(container.read(settingsProvider).homeRecommendations, isFalse);
    final listening = container.read(settingsProvider).homeContinueListening;
    await _tap(tester, find.text('Continue listening'));
    expect(container.read(settingsProvider).homeContinueListening, !listening);
  });

  testWidgets('type, motion and blur are kept', (tester) async {
    final container = await _open(tester, part: SettingsPart.text);
    final font = container.read(themeProvider).useSystemFont;
    await _tap(tester, find.text('Use system font'));
    expect(container.read(themeProvider).useSystemFont, !font);

    final hero = container.read(settingsProvider).heroAnimationsEnabled;
    await _tap(tester, find.text('Hero animations'));
    expect(container.read(settingsProvider).heroAnimationsEnabled, !hero);
    expect(
      find.byKey(const ValueKey('animation-speed-slider')),
      findsOneWidget,
    );

    final blur = container.read(settingsProvider).forceBackdropBlur;
    await _tap(tester, find.text('Always use blur effects'));
    expect(container.read(settingsProvider).forceBackdropBlur, !blur);
    expect(tester.takeException(), isNull);
  });

  for (final style in ['material', 'mornye']) {
    testWidgets('performance mode is on until it is turned off, in $style', (
      tester,
    ) async {
      final container = await _open(
        tester,
        part: SettingsPart.text,
        prefs: {kThemeStyleKey: style},
        boost: true,
      );
      final row = find.text(_l10n.appearancePerformanceMode);
      expect(container.read(settingsProvider).performanceMode, isTrue);
      await _tap(tester, row);
      expect(container.read(settingsProvider).performanceMode, isFalse);
      await _tap(tester, row);
      expect(container.read(settingsProvider).performanceMode, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('performance mode is only offered where it works', (
    tester,
  ) async {
    await _open(tester, part: SettingsPart.text);
    expect(_row(_l10n.appearancePerformanceMode), findsNothing);
    bool listed(SettingsSearchCatalog catalog) => catalog.appearance.any(
      (entry) => entry.title == _l10n.appearancePerformanceMode,
    );
    expect(listed(SettingsSearchCatalog(_l10n)), isFalse);
    expect(listed(SettingsSearchCatalog(_l10n, performanceMode: true)), isTrue);
  });

  testWidgets('search lands on performance mode', (tester) async {
    final label = _l10n.appearancePerformanceMode;
    expect(
      appearanceSectionFor(_l10n, label),
      AppearanceSettingsSection.textAndMotion,
    );
    await _open(tester, part: SettingsPart.text, search: label, boost: true);
    expect(find.byKey(ValueKey('settings-highlight:$label')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, part) in [
    ('App Style', SettingsPart.theme),
    ('AMOLED Dark', SettingsPart.theme),
    (_l10n.appearanceSoftLightBackground, SettingsPart.theme),
    ('App Language', SettingsPart.theme),
    for (final row in _layoutRows) (row, SettingsPart.layout),
    for (final row in _textMotionRows) (row, SettingsPart.text),
  ]) {
    testWidgets('search lands on $label in ${part.name}', (tester) async {
      // Open a theme-specific option while it would normally be hidden.
      final mode = label == _l10n.appearanceSoftLightBackground
          ? 'dark'
          : 'light';
      await _open(
        tester,
        part: part,
        prefs: {kThemeModeKey: mode},
        search: label,
      );
      final row = find.byKey(ValueKey('settings-highlight:$label'));
      expect(row, findsOneWidget);
      expect(
        tester.getRect(row).overlaps(tester.getRect(find.byType(Scaffold))),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
  }

  test('every search entry leads to the part that shows it', () {
    final all = {for (final rows in _rows.values) ...rows};
    for (final entry in SettingsSearchCatalog(
      _l10n,
      mornye: false,
    ).appearance) {
      // The section labels lead their groups; the rest are rows.
      if (!all.contains(entry.targetLabel)) continue;
      expect(
        appearanceSectionFor(_l10n, entry.targetLabel),
        _layoutRows.contains(entry.targetLabel)
            ? AppearanceSettingsSection.layout
            : _textMotionRows.contains(entry.targetLabel)
            ? AppearanceSettingsSection.textAndMotion
            : null,
        reason: entry.targetLabel,
      );
    }
  });

  test('search has an entry for every Appearance row on a phone', () {
    final titles = {
      for (final entry in SettingsSearchCatalog(_l10n).appearance) entry.title,
    };
    expect(
      titles,
      containsAll([
        _l10n.appearanceStyle,
        _l10n.appearanceAnimationSpeed,
        _l10n.appearanceCustomFont,
        _l10n.appearanceHideStatusBar,
      ]),
    );
  });

  testWidgets('Mornye keeps its page without drawings or Advanced', (
    tester,
  ) async {
    await _open(tester, prefs: {kThemeStyleKey: 'mornye'});
    expect(find.byType(SettingsPreviewRow, skipOffstage: false), findsNothing);
    expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
    await _show(tester, find.text('Use system font'));
  });

  testWidgets('a Material computer has its window mode, not a status bar', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _open(tester, part: SettingsPart.layout, size: const Size(1280, 800));
    expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
    await _show(tester, find.byType(DesktopWindowModeSetting));
    expect(
      find.byKey(const ValueKey('hide-status-bar'), skipOffstage: false),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Search can show its results as covers', (tester) async {
    final container = await _open(tester, part: SettingsPart.layout);
    final row = find.byKey(const ValueKey('cover-search'));
    await _show(tester, row);
    expect(container.read(settingsProvider).coverSearch, isFalse);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).coverSearch, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(loadBootstrapSettings(prefs).coverSearch, isTrue);

    // Search in Settings leads to it, but not where the sleeves never show.
    bool listed({bool mornye = false}) => SettingsSearchCatalog(
      _l10n,
      mornye: mornye,
    ).appearance.any((e) => e.title == _l10n.appearanceCoverSearch);
    expect(listed(), isTrue);
    expect(listed(mornye: true), isFalse);
    expect(
      appearanceSectionFor(_l10n, _l10n.appearanceCoverSearch),
      AppearanceSettingsSection.layout,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material computer can keep its player expanded', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final container = await _open(
      tester,
      part: SettingsPart.layout,
      size: const Size(1280, 800),
    );
    final row = find.byKey(const ValueKey('desktop-player-expanded'));
    await _show(tester, row);
    expect(container.read(settingsProvider).desktopPlayerExpanded, isFalse);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).desktopPlayerExpanded, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(loadBootstrapSettings(prefs).desktopPlayerExpanded, isTrue);

    // Search leads to it, and leaves it out where no such player shows.
    bool listed({bool mornye = false, bool builtInPlayer = true}) =>
        SettingsSearchCatalog(
          _l10n,
          mornye: mornye,
          builtInPlayer: builtInPlayer,
        ).appearance.any((e) => e.title == _l10n.desktopPlayerExpanded);
    expect(listed(), isTrue);
    expect(listed(mornye: true), isFalse);
    expect(listed(builtInPlayer: false), isFalse);
    expect(
      appearanceSectionFor(_l10n, _l10n.desktopPlayerExpanded),
      AppearanceSettingsSection.layout,
    );
    debugDesktopPlatformOverride = false;
    expect(listed(), isFalse);
    expect(tester.takeException(), isNull);
  });
}
