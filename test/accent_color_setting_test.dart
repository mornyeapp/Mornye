import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_look.dart';
import 'package:mornye/screens/settings/accent_color_setting.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/dynamic_color_wrapper.dart';
import 'package:mornye/utils/color_code.dart';
import 'package:mornye/widgets/color_track_slider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));
const _pink = Color(0xFFFF3D8B);

late SharedPreferences _stored;

Future<ProviderContainer> _open(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  Size size = const Size(390, 1000),
}) async {
  SharedPreferences.setMockInitialValues({
    kUseDynamicColorKey: false,
    ...prefs,
  });
  _stored = await SharedPreferences.getInstance();
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialThemeSettingsProvider.overrideWithValue(
          loadBootstrapThemeSettings(_stored),
        ),
      ],
      child: DynamicColorWrapper(
        builder: (light, dark, mode) => MaterialApp(
          theme: light,
          darkTheme: dark,
          themeMode: mode,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SingleChildScrollView(child: AccentColorSetting()),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(AccentColorSetting)),
  );
}

final _own = find.byKey(const ValueKey('accent-own'));
final _field = find.byType(EditableText);
final _hue = find.byWidgetPredicate(
  (widget) =>
      widget is ColorTrackSlider &&
      widget.semanticLabel == _l10n.appearanceColorHue,
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Color _primary(WidgetTester tester) => Theme.of(
  tester.element(find.byType(AccentColorSetting)),
).colorScheme.primary;

void main() {
  group('a color code', () {
    test('is read the ways people write it', () {
      const green = Color(0xFF1DB954);
      for (final text in [
        '#1DB954',
        '1db954',
        ' #1db954 ',
        '29, 185, 84',
        '29 185 84',
        'rgb(29, 185, 84)',
        'RGB(29 185 84)',
      ]) {
        expect(parseColorCode(text), green, reason: text);
      }
      expect(parseColorCode('#f0a'), const Color(0xFFFF00AA));
      expect(colorCode(green), '#1DB954');
      expect(colorCode(const Color(0xFF00000A)), '#00000A');
    });

    test('is nothing else', () {
      for (final text in ['', '#', '1DB95', '#1DB9544', '256, 0, 0', 'pink']) {
        expect(parseColorCode(text), isNull, reason: text);
      }
    });
  });

  group('a scheme', () {
    test('differs with each palette, and the calm one is the known one', () {
      for (final brightness in Brightness.values) {
        final schemes = {
          for (final palette in AccentPalette.values)
            AppTheme.seedScheme(_pink, brightness, palette: palette),
        };
        expect(schemes, hasLength(AccentPalette.values.length));
        expect(
          schemes.first,
          ColorScheme.fromSeed(seedColor: _pink, brightness: brightness),
        );
      }
    });

    test('of a gray is black and white in every palette', () {
      for (final seed in [
        accentGray,
        const Color(0xFF000000),
        const Color(0xFFFFFFFF),
      ]) {
        final schemes = {
          for (final palette in AccentPalette.values)
            AppTheme.seedScheme(seed, Brightness.light, palette: palette),
        };
        final accent = schemes.single.primary;
        expect((accent.r, accent.g), (accent.g, accent.b));
      }
    });

    test('of the first run follows the palette', () {
      final look = OnboardingLook(
        theme: ThemeSettings(
          useDynamicColor: false,
          seedColorValue: _pink.toARGB32(),
          accentPalette: AccentPalette.faithful,
        ),
        wallpaper: null,
        platform: Brightness.light,
      );
      expect(
        look.scheme.primary,
        AppTheme.seedScheme(
          _pink,
          Brightness.light,
          palette: AccentPalette.faithful,
        ).primary,
      );
    });
  });

  test('the color and the palette outlast the app', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final themes = container.read(themeProvider.notifier);
    await themes.setCustomSeedColor(_pink);
    await themes.setAccentPalette(AccentPalette.vibrant);
    final loaded = loadBootstrapThemeSettings(prefs);
    expect(loaded.seedColor, _pink);
    expect(loaded.accentPalette, AccentPalette.vibrant);
    expect(ThemeSettings.fromJson(loaded.toJson()), loaded);

    await themes.setSeedColor(accentPresets[1]);
    final kept = loadBootstrapThemeSettings(prefs);
    expect(kept.seedColor, accentPresets[1]);
    expect(kept.customSeedColorValue, _pink.toARGB32());
    expect(accentPaletteFromString('no such palette'), AccentPalette.calm);
  });

  testWidgets('a palette restyles the app at once', (tester) async {
    final container = await _open(tester);
    final before = _primary(tester);
    await _tap(tester, find.byKey(const ValueKey(AccentPalette.vibrant)));
    expect(container.read(themeProvider).accentPalette, AccentPalette.vibrant);
    expect(find.text(_l10n.appearancePaletteVibrantAbout), findsOneWidget);
    expect(_primary(tester), isNot(before));
  });

  testWidgets('black and white rest the palettes', (tester) async {
    final container = await _open(tester);
    final gray = find.bySemanticsLabel(_l10n.appearanceBlackAndWhite);
    await tester.ensureVisible(gray);
    await _tap(tester, gray);
    expect(container.read(themeProvider).seedColor, accentGray);
    expect(find.text(_l10n.appearancePaletteGray), findsOneWidget);
    expect(_hue, findsNothing);

    await tester.tap(
      find.byKey(const ValueKey(AccentPalette.expressive)),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(container.read(themeProvider).accentPalette, AccentPalette.calm);
  });

  testWidgets('a written code shows as it is, and is kept', (tester) async {
    final container = await _open(tester);
    expect(_field, findsNothing);
    await _tap(tester, _own);
    expect(_hue, findsOneWidget);
    expect(find.byType(ColorTrackSlider), findsOneWidget);

    await tester.enterText(_field, '#ff3d');
    await tester.pumpAndSettle();
    expect(container.read(themeProvider).seedColor, accentPresets.first);
    await tester.enterText(_field, '#ff3d8b');
    await tester.pumpAndSettle();
    final theme = container.read(themeProvider);
    expect(theme.seedColor, _pink);
    expect(theme.accentPalette, AccentPalette.faithful);
    // Strength and lightness count now.
    expect(find.byType(ColorTrackSlider), findsNWidgets(3));

    // Another swatch leaves it on the first tile.
    await _tap(
      tester,
      find.bySemanticsLabel(
        _l10n.appearanceSelectAccentColor(colorCode(accentPresets[1])),
      ),
    );
    expect(_field, findsNothing);
    expect(container.read(themeProvider).seedColor, accentPresets[1]);
    await _tap(tester, _own);
    expect(container.read(themeProvider).seedColor, _pink);
    expect(find.text('#FF3D8B'), findsOneWidget);
  });

  testWidgets('a code leaves a picked palette alone', (tester) async {
    final container = await _open(tester);
    await _tap(tester, find.byKey(const ValueKey(AccentPalette.expressive)));
    await _tap(tester, _own);
    await tester.enterText(_field, '29, 185, 200');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final theme = container.read(themeProvider);
    expect(theme.seedColor, const Color(0xFF1DB9C8));
    expect(theme.accentPalette, AccentPalette.expressive);
  });

  testWidgets('text that is no color says how to write one', (tester) async {
    final container = await _open(tester);
    await _tap(tester, _own);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': 'a very long line of words that names no color at all'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _tap(tester, find.byTooltip(_l10n.actionPaste));
    expect(find.text(_l10n.appearanceColorCodeError), findsOneWidget);
    expect(container.read(themeProvider).seedColor, accentPresets.first);

    await tester.enterText(_field, '#1DB954');
    await tester.pumpAndSettle();
    expect(find.text(_l10n.appearanceColorCodeError), findsNothing);
  });

  testWidgets('a drag changes the color and nothing else', (tester) async {
    final container = await _open(tester);
    await _tap(tester, _own);
    final gesture = await tester.startGesture(tester.getCenter(_hue));
    await gesture.moveBy(const Offset(40, 0));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 100));
    // The app follows the finger; storage waits for its end.
    final during = container.read(themeProvider).seedColor;
    expect(during, isNot(accentPresets.first));
    expect(_stored.getInt(kSeedColorKey), isNull);
    await gesture.up();
    await tester.pumpAndSettle();
    final theme = container.read(themeProvider);
    expect(theme.accentPalette, AccentPalette.calm);
    expect(_stored.getInt(kSeedColorKey), theme.seedColorValue);
    expect(find.text(colorCode(theme.seedColor)), findsOneWidget);
  });

  testWidgets('the arrow keys move a slider', (tester) async {
    final container = await _open(tester);
    await _tap(tester, _own);
    Focus.of(
      tester.element(
        find.descendant(of: _hue, matching: find.byType(GestureDetector)),
      ),
    ).requestFocus();
    await tester.pump();
    final before = tester.widget<ColorTrackSlider>(_hue).value;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ColorTrackSlider>(_hue).value,
      closeTo(before + .01, .001),
    );
    expect(container.read(themeProvider).customSeedColorValue, isNot(0));
  });

  testWidgets('a color from the first run moves to the first tile', (
    tester,
  ) async {
    final container = await _open(tester, prefs: {kSeedColorKey: 0xFFFFB02E});
    expect(_hue, findsOneWidget);
    await _tap(
      tester,
      find.bySemanticsLabel(
        _l10n.appearanceSelectAccentColor(colorCode(accentPresets.first)),
      ),
    );
    final theme = container.read(themeProvider);
    expect(theme.seedColor, accentPresets.first);
    expect(theme.customSeedColorValue, 0xFFFFB02E);
  });

  for (final (name, size) in [
    ('a small phone', const Size(320, 900)),
    ('a wide page', const Size(1100, 900)),
  ]) {
    testWidgets('fits $name with the longest names', (tester) async {
      for (final locale in AppLocalizations.supportedLocales) {
        tester.platformDispatcher.localesTestValue = [locale];
        await _open(
          tester,
          prefs: {
            kSeedColorKey: _pink.toARGB32(),
            kAccentPaletteKey: 'faithful',
          },
          size: size,
        );
        expect(tester.takeException(), isNull, reason: '$locale');
        await tester.pumpWidget(const SizedBox());
      }
      tester.platformDispatcher.clearLocalesTestValue();
    });
  }
}
