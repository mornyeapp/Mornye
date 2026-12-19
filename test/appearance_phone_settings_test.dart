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
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/dynamic_color_wrapper.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews_appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_icon_finder.dart';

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
final _advanced = find.byKey(_advancedKey);
final _palette = find.byWidgetPredicate(
  (widget) => '${widget.runtimeType}' == '_ColorPalettePicker',
  skipOffstage: false,
);

/// Anything on the page, on screen or not.
Finder _any(Type type) => find.byType(type, skipOffstage: false);
Finder _row(String title) => find.text(title, skipOffstage: false);

void main() {
  testWidgets('style and theme drawings follow their rows', (tester) async {
    final container = await _open(tester);
    expect(_widget<AppStylePreview>(tester).mornye, isFalse);
    expect(_widget<ThemeModePreview>(tester).mode, ThemeMode.system);
    // Pure black only matters in the dark.
    expect(_row('AMOLED Dark'), findsNothing);

    await _tap(tester, _segment('Dark'));
    expect(_widget<ThemeModePreview>(tester).mode, ThemeMode.dark);
    await _tap(tester, find.text('AMOLED Dark'));
    expect(container.read(themeProvider).useAmoled, isTrue);
    expect(_widget<ThemeModePreview>(tester).black, isTrue);

    await _tap(tester, _segment('Light'));
    expect(_widget<ThemeModePreview>(tester).mode, ThemeMode.light);
    expect(_row('AMOLED Dark'), findsNothing);
    expect(tester.takeException(), isNull);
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

  testWidgets('the Library drawing follows view, status bar and size', (
    tester,
  ) async {
    final container = await _open(tester);
    await _show(tester, find.byType(LayoutPreview));
    var preview = _widget<LayoutPreview>(tester);
    expect((preview.grid, preview.statusBar, preview.size), (true, true, 1.0));

    await _tap(tester, _segment('List'));
    await _tap(tester, find.text('Hide status bar'));
    preview = _widget<LayoutPreview>(tester);
    expect((preview.grid, preview.statusBar), (false, false));

    // The drawing takes the size while the slider moves; the app takes it
    // when the slider is let go.
    final slider = find.byKey(const ValueKey('interface-size-slider'));
    await _show(tester, slider);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    for (var step = 0; step < 6; step++) {
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    preview = _widget<LayoutPreview>(tester);
    expect(preview.size, greaterThan(1));
    expect(preview.applied, 1);
    expect(container.read(settingsProvider).interfaceScale, 1);
    await gesture.up();
    await tester.pumpAndSettle();
    final saved = container.read(settingsProvider).interfaceScale;
    expect(saved, greaterThan(1));
    preview = _widget<LayoutPreview>(tester);
    expect((preview.size, preview.applied), (saved, saved));
  });

  testWidgets('the Home drawing follows the Home switches', (tester) async {
    await _open(tester);
    await _show(tester, find.byType(HomePreview));
    expect(_widget<HomePreview>(tester).shows(HomeSection.recommended), isTrue);
    await _tap(tester, find.text('Recommended for you'));
    expect(
      _widget<HomePreview>(tester).shows(HomeSection.recommended),
      isFalse,
    );
  });

  testWidgets('type and motion wait behind Advanced with their drawings', (
    tester,
  ) async {
    final container = await _open(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AppearanceSettingsPage)),
    );
    for (final title in [
      'Use system font',
      'Custom font',
      'Hero animations',
      'Animation speed',
      'Always use blur effects',
    ]) {
      expect(_row(title), findsNothing);
    }
    await _show(tester, _advanced);
    expect(find.text(l10n.settingsAdvancedCount(5)), findsOneWidget);
    await _tap(tester, _advanced);
    for (final title in [
      'Use system font',
      'Custom font',
      'Hero animations',
      'Animation speed',
      'Always use blur effects',
    ]) {
      await _show(tester, find.text(title));
    }

    expect(_widget<FontSamplePreview>(tester).name, AppTheme.bundledFontFamily);
    await _tap(tester, find.text('Use system font'));
    expect(_widget<FontSamplePreview>(tester).name, isNull);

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

  for (final label in [
    'App Style',
    'Hide status bar',
    'Interface size',
    'Use system font',
    'Custom font',
    'Hero animations',
    'Animation speed',
    'Always use blur effects',
    'AMOLED Dark',
  ]) {
    testWidgets('search lands on $label', (tester) async {
      // Light, so pure black is hidden until search asks for it.
      await _open(tester, prefs: {kThemeModeKey: 'light'}, search: label);
      final row = find.byKey(ValueKey('settings-highlight:$label'));
      expect(row, findsOneWidget);
      expect(
        tester.getRect(row).overlaps(tester.getRect(find.byType(Scaffold))),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
  }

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
    expect(_any(AppStylePreview), findsNothing);
    expect(_any(ThemeModePreview), findsNothing);
    expect(_any(LayoutPreview), findsNothing);
    expect(_any(HomePreview), findsNothing);
    expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
    await _show(tester, find.text('Use system font'));
  });

  testWidgets('a Material tablet keeps its page', (tester) async {
    await _open(tester, size: const Size(800, 1200));
    expect(_any(AppStylePreview), findsNothing);
    expect(_any(LayoutPreview), findsNothing);
    expect(_any(HomePreview), findsNothing);
    expect(find.byKey(_advancedKey, skipOffstage: false), findsNothing);
    expect(findAppIcon(Icons.play_circle_fill), findsOneWidget);
    await _show(tester, find.text('Use system font'));
  });
}
