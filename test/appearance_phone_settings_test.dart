import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/appearance_settings_page.dart';
import 'package:mornye/screens/settings/selection_buttons_page.dart';
import 'package:mornye/theme/dynamic_color_wrapper.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/desktop/desktop_window_controls.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_appearance.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_icon_finder.dart';
import 'support/page_back.dart';
import 'support/tooltip_finder.dart';

Future<ProviderContainer> _open(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  String? search,
  Size size = const Size(390, 1000),
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final stored = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  Widget page = const MornyeSettingsTheme(child: AppearanceSettingsPage());
  if (search != null) {
    page = SettingsSearchHighlightScope(targetLabel: search, child: page);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialThemeSettingsProvider.overrideWithValue(
          loadBootstrapThemeSettings(stored),
        ),
      ],
      child: DynamicColorWrapper(
        builder: (light, dark, mode) => MaterialApp(
          theme: light,
          darkTheme: dark,
          themeMode: mode,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: page,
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

T _widget<T extends Widget>(WidgetTester tester) =>
    tester.widget<T>(find.byType(T));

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

/// Anything on the page, on screen or not.
Finder _any(Type type) => find.byType(type, skipOffstage: false);
Finder _row(String title) => find.text(title, skipOffstage: false);

final _l10n = lookupAppLocalizations(const Locale('en'));

/// Opens the part of Appearance named [title] from its row.
Future<void> _openPart(WidgetTester tester, String title) async {
  await _tap(
    tester,
    find.ancestor(
      of: find.text(title),
      matching: find.byType(SettingsCategoryRow),
    ),
  );
  expect(find.text(title), findsWidgets);
  expect(find.byType(SettingsCategoryRow), findsNothing);
}

/// Every option of each place, as a Material phone in the dark shows it.
final _pageRows = [
  'Material',
  'Mornye',
  'AMOLED Dark',
  'Dynamic Color',
  'App Language',
];
final _layoutRows = [
  'Interface size',
  'Hide status bar',
  'Library view',
  'Buttons when selecting',
  'Continue listening',
  'Recommended for you',
  'Edit Home',
  // Android only, and tests run as Android.
  'Customize player widget',
];
final _textMotionRows = [
  'Use system font',
  'Custom font',
  'Hero animations',
  'Animation speed',
  'Always use blur effects',
];

void main() {
  testWidgets('style and theme restyle the page itself, without drawings', (
    tester,
  ) async {
    final container = await _open(tester);
    for (final row in ['Material', 'Light']) {
      final group = find.ancestor(
        of: row == 'Light' ? _segment(row) : find.text(row),
        matching: find.byType(SettingsGroup),
      );
      expect(
        find.descendant(of: group, matching: _any(SettingsPreviewRow)),
        findsNothing,
      );
    }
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
    // The theme card leads the Color group.
    expect(findAppIcon(Icons.play_circle_fill), findsOneWidget);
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

  testWidgets('the theme card fits a small phone at a large Interface size', (
    tester,
  ) async {
    // A 360 dp phone at 130% lays the page out in about 277 dp.
    await _open(tester, size: const Size(277, 800));
    await _show(tester, findAppIcon(Icons.play_circle_fill));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Library drawing follows Library view alone', (tester) async {
    final container = await _open(tester);
    await _openPart(tester, _l10n.appearancePartLayout);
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

    // Size and the status bar change this page, so their group has no
    // drawing.
    final layout = find.ancestor(
      of: find.text('Interface size'),
      matching: find.byType(SettingsGroup),
    );
    expect(
      find.descendant(of: layout, matching: _any(SettingsPreviewRow)),
      findsNothing,
    );
    await _tap(tester, find.text('Hide status bar'));
    expect(container.read(settingsProvider).hideStatusBar, isTrue);

    await _show(tester, find.byType(LibraryViewPreview));
    expect(_widget<LibraryViewPreview>(tester).grid, isTrue);
    await _tap(tester, _segment('List'));
    expect(_widget<LibraryViewPreview>(tester).grid, isFalse);
  });

  testWidgets('the Library group opens the selection bar buttons', (
    tester,
  ) async {
    await _open(tester);
    await _openPart(tester, _l10n.appearancePartLayout);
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

  testWidgets('the Home drawing follows the Home switches', (tester) async {
    await _open(tester);
    await _openPart(tester, _l10n.appearancePartLayout);
    await _show(tester, find.byType(HomePreview));
    expect(_widget<HomePreview>(tester).shows(HomeSection.recommended), isTrue);
    await _tap(tester, find.text('Recommended for you'));
    expect(
      _widget<HomePreview>(tester).shows(HomeSection.recommended),
      isFalse,
    );
  });

  testWidgets('every option shows without an expander, on the page or a part', (
    tester,
  ) async {
    await _open(tester, prefs: {kThemeModeKey: 'dark'});
    expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
    for (final title in _pageRows) {
      await _show(tester, find.text(title));
    }
    for (final title in [..._layoutRows, ..._textMotionRows]) {
      expect(_row(title), findsNothing, reason: title);
    }
    // Each part row says what is inside, with the value it holds now.
    expect(find.text(_l10n.appearancePartLayoutHint('100%')), findsOneWidget);
    expect(
      find.text(_l10n.appearancePartTextMotionHint('100%')),
      findsOneWidget,
    );
    for (final (part, rows) in [
      (_l10n.appearancePartLayout, _layoutRows),
      (_l10n.appearancePartTextMotion, _textMotionRows),
    ]) {
      await _openPart(tester, part);
      expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
      for (final title in rows) {
        await _show(tester, find.text(title));
      }
      await tester.scrollUntilVisible(
        findByTooltip('Back'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await pageBack(tester);
      await tester.pumpAndSettle();
      expect(find.text(_l10n.appearanceTitle), findsWidgets);
      await _show(tester, find.text(part));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('type and motion open as a part with their drawings', (
    tester,
  ) async {
    final container = await _open(tester);
    await _openPart(tester, _l10n.appearancePartTextMotion);
    for (final title in _textMotionRows) {
      await _show(tester, find.text(title));
    }

    // The page's own text shows the font, so the row has no drawing.
    final font = container.read(themeProvider).useSystemFont;
    await _tap(tester, find.text('Use system font'));
    expect(container.read(themeProvider).useSystemFont, !font);

    expect(_widget<AnimationSpeedPreview>(tester).speed, 1);
    expect(
      find.byKey(const ValueKey('animation-speed-slider')),
      findsOneWidget,
    );

    final blur = container.read(settingsProvider).forceBackdropBlur;
    await _tap(tester, find.text('Always use blur effects'));
    expect(container.read(settingsProvider).forceBackdropBlur, !blur);
    expect(
      _widget<BlurPreview>(tester).frosted,
      container.read(backdropBlurEnabledProvider),
    );
    expect(tester.takeException(), isNull);
  });

  for (final (label, place) in [
    ('App Style', _l10n.appearanceTitle),
    ('AMOLED Dark', _l10n.appearanceTitle),
    (_l10n.appearanceSoftLightBackground, _l10n.appearanceTitle),
    ('App Language', _l10n.appearanceTitle),
    for (final row in _layoutRows) (row, _l10n.appearancePartLayout),
    for (final row in _textMotionRows) (row, _l10n.appearancePartTextMotion),
  ]) {
    testWidgets('search lands on $label in $place', (tester) async {
      // Open a theme-specific option while it would normally be hidden.
      final mode = label == _l10n.appearanceSoftLightBackground
          ? 'dark'
          : 'light';
      await _open(tester, prefs: {kThemeModeKey: mode}, search: label);
      // A row of a part opens that part in place of the page, whose own
      // rows list the parts.
      expect(find.text(place), findsWidgets);
      expect(
        find.byType(SettingsCategoryRow, skipOffstage: false),
        place == _l10n.appearanceTitle ? findsNWidgets(2) : findsNothing,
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

  testWidgets('every search entry opens a place that shows it', (tester) async {
    final all = {..._pageRows, ..._layoutRows, ..._textMotionRows};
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

  testWidgets('search has an entry for every Appearance row on a phone', (
    tester,
  ) async {
    await _open(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AppearanceSettingsPage)),
    );
    final titles = {
      for (final entry in SettingsSearchCatalog(l10n).appearance) entry.title,
    };
    expect(
      titles,
      containsAll([
        l10n.appearanceStyle,
        l10n.appearanceAnimationSpeed,
        l10n.appearanceCustomFont,
        l10n.appearanceHideStatusBar,
      ]),
    );
  });

  testWidgets('Mornye keeps its page without drawings or Advanced', (
    tester,
  ) async {
    await _open(tester, prefs: {kThemeStyleKey: 'mornye'});
    expect(_any(SettingsPreviewRow), findsNothing);
    expect(_any(LibraryViewPreview), findsNothing);
    expect(_any(HomePreview), findsNothing);
    expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
    await _show(tester, find.text('Use system font'));
  });

  testWidgets('a Material tablet leads the rows with their drawings', (
    tester,
  ) async {
    await _open(tester, size: const Size(800, 1200));
    expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
    expect(find.text('Use system font'), findsNothing);
    // The theme card heads the color rows in their group.
    final colors = find
        .ancestor(
          of: find.text('Dynamic Color'),
          matching: find.byType(SettingsGroup),
        )
        .first;
    final card = find.descendant(
      of: colors,
      matching: findAppIcon(Icons.play_circle_fill),
    );
    expect(card, findsOneWidget);
    final row = tester.getRect(
      find
          .ancestor(
            of: find.text('Dynamic Color'),
            matching: find.byType(SettingsSwitchItem),
          )
          .first,
    );
    final cardRect = tester.getRect(card);
    expect(cardRect.bottom, lessThan(row.top));
    expect(cardRect.left, greaterThan(row.left));
    expect(cardRect.right, lessThan(row.right));
    // A part opens on its own page, as on a phone.
    await _openPart(tester, _l10n.appearancePartLayout);
    await _show(tester, find.byKey(const ValueKey('hide-status-bar')));
    // A drawing is held to its cap, centred over the row it explains.
    final view = find.text(_l10n.appearanceHistoryView, skipOffstage: false);
    await _show(tester, view);
    final drawing = tester.getRect(
      find.ancestor(
        of: find.byType(LibraryViewPreview),
        matching: find.byType(SettingsPreviewRow),
      ),
    );
    final group = tester.getRect(
      find.ancestor(of: view, matching: find.byType(SettingsGroup)).first,
    );
    final window = tester.getRect(find.byType(LibraryViewPreview));
    expect(drawing.bottom, lessThan(tester.getRect(view).top));
    expect(drawing.width, greaterThan(group.width - 64));
    expect(window.width, lessThanOrEqualTo(settingsDrawingMaxWidth));
    expect(window.center.dx, moreOrLessEquals(group.center.dx, epsilon: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material computer has its window mode, not a status bar', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _open(tester, size: const Size(1280, 800));
    expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
    await _openPart(tester, _l10n.appearancePartLayout);
    await _show(tester, find.byType(DesktopWindowModeSetting));
    expect(
      find.byKey(const ValueKey('hide-status-bar'), skipOffstage: false),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Search can show its results as covers', (tester) async {
    final container = await _open(tester);
    await _openPart(tester, _l10n.appearancePartLayout);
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
    final container = await _open(tester, size: const Size(1280, 800));
    await _openPart(tester, _l10n.appearancePartLayout);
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
