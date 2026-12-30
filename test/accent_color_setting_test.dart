import 'package:flutter/rendering.dart' show debugOnProfilePaint;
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
    test(
      'each palette sample matches a full scheme before and after selection',
      () {
        for (final seed in const [
          Color(0xff3d5bc1),
          Color(0xff019752),
          Color(0xffb2312b),
          Color(0xfff7b41c),
          Color(0xff686867),
        ]) {
          for (final brightness in Brightness.values) {
            for (final palette in AccentPalette.values) {
              final preview = AppTheme.paletteSample(seed, brightness, palette);
              final full = AppTheme.seedScheme(
                seed,
                brightness,
                palette: palette,
              );
              expect(preview, (
                a: full.primary,
                b: full.tertiary,
                c: full.primaryContainer,
                d: full.tertiaryContainer,
                mark: brightness == Brightness.dark
                    ? full.inversePrimary
                    : full.primary,
              ), reason: '$seed, $brightness, $palette');
              expect(
                AppTheme.paletteSample(seed, brightness, palette),
                preview,
              );
            }
          }
        }
      },
    );

    test('keeps the visible swatches through a long color drag', () {
      ColorScheme scheme(Color seed) => AppTheme.seedScheme(
        seed,
        Brightness.dark,
        palette: AccentPalette.faithful,
      );
      final swatch = scheme(accentPresets.first);
      final old = scheme(_pink);
      for (var step = 0; step < 180; step++) {
        scheme(Color(0xff408000 + step));
        expect(scheme(accentPresets.first), same(swatch));
      }
      expect(scheme(_pink), isNot(same(old)));
      expect(scheme(_pink), old);
    });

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

  testWidgets('the preset tiles stay in place through a theme tween', (
    tester,
  ) async {
    final container = await _open(tester);
    await _tap(tester, _own);
    await container.read(themeProvider.notifier).setCustomSeedColor(_pink);
    await tester.pump();
    final tiles = {
      tester.element(_own),
      for (final palette in AccentPalette.values)
        tester.element(find.byKey(ValueKey(palette))),
    };
    final previous = debugOnRebuildDirtyWidget;
    var builds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (tiles.contains(element)) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    Color primary() =>
        tester.widget<Theme>(find.byType(Theme).first).data.colorScheme.primary;
    final before = primary();
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(primary(), isNot(before));
    expect(builds, 0);
    await tester.pumpAndSettle();
  });

  testWidgets('opening and dragging leave unselected presets alone', (
    tester,
  ) async {
    final container = await _open(tester);
    List<Widget> presets() => tester
        .widget<Row>(find.ancestor(of: _own, matching: find.byType(Row)).first)
        .children
        .skip(1)
        .toList();
    final before = presets();
    expect(before.length, accentPresets.length + 1);
    await _tap(tester, _own);
    final opened = presets();
    // At most one check can move from a preset to the custom tile.
    expect(
      opened.where(before.contains).length,
      greaterThanOrEqualTo(before.length - 1),
    );
    await container.read(themeProvider.notifier).setCustomSeedColor(_pink);
    await tester.pump();
    expect(presets(), orderedEquals(opened));
    await tester.pumpAndSettle();
  });

  testWidgets('only the gradients that depend on a slider change', (
    tester,
  ) async {
    await _open(tester, prefs: {kAccentPaletteKey: 'faithful'});
    await _tap(tester, _own);
    final sliders = find.byType(ColorTrackSlider);
    List<Color> gradient(int index) =>
        tester.widget<ColorTrackSlider>(sliders.at(index)).colors;
    for (final index in [1, 2]) {
      final before = gradient(index);
      final other = gradient(3 - index);
      await tester.tap(sliders.at(index));
      await tester.pumpAndSettle();
      expect(gradient(index), same(before));
      expect(gradient(3 - index), isNot(other));
    }
  });

  for (final wait in [10, 100]) {
    testWidgets('a cancelled hue drag after $wait ms restores the color', (
      tester,
    ) async {
      final container = await _open(tester);
      await _tap(tester, _own);
      final before = container.read(themeProvider);
      final handle = tester.widget<ColorTrackSlider>(_hue).value;
      final finger = await tester.startGesture(tester.getCenter(_hue));
      await finger.moveBy(const Offset(40, 0));
      await finger.moveBy(const Offset(40, 0));
      await tester.pump(Duration(milliseconds: wait));
      expect(tester.widget<ColorTrackSlider>(_hue).value, isNot(handle));
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(container.read(themeProvider), before);
      expect(tester.widget<ColorTrackSlider>(_hue).value, handle);
      expect(_stored.getInt(kSeedColorKey), isNull);
      expect(_stored.getInt(kCustomSeedColorKey), isNull);
      await _tap(tester, _hue);
      expect(_stored.getInt(kSeedColorKey), isNotNull);
    });
  }

  testWidgets('closing the editor during a drag discards just the preview', (
    tester,
  ) async {
    final container = await _open(tester);
    await _tap(tester, _own);
    final before = container.read(themeProvider);
    final finger = await tester.startGesture(tester.getCenter(_hue));
    await finger.moveBy(const Offset(88, 0));
    await tester.pump(const Duration(milliseconds: 110));
    expect(container.read(themeProvider).seedColor, isNot(before.seedColor));
    await container.read(themeProvider.notifier).setUseDynamicColor(true);
    await tester.pumpAndSettle();
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(_hue, findsNothing);
    expect(
      container.read(themeProvider),
      before.copyWith(useDynamicColor: true),
    );
    expect(_stored.getBool(kUseDynamicColorKey), isTrue);
    expect(_stored.getInt(kSeedColorKey), isNull);
  });

  testWidgets('holding a slider paints the widening track at 120 Hz', (
    tester,
  ) async {
    await _open(tester);
    await _tap(tester, _own);
    final finger = await tester.startGesture(tester.getCenter(_hue));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    final track = find.descendant(of: _hue, matching: find.byType(CustomPaint));
    final painter = tester.widget<CustomPaint>(track).painter;
    final box = tester.renderObject(track);
    final previous = debugOnProfilePaint;
    var painted = false;
    debugOnProfilePaint = (object) {
      previous?.call(object);
      if (object == box) painted = true;
    };
    addTearDown(() => debugOnProfilePaint = previous);
    for (var frame = 0; frame < 12; frame++) {
      painted = false;
      await tester.pump(const Duration(microseconds: 8333));
      expect(painted, isTrue, reason: 'frame $frame');
      expect(tester.widget<CustomPaint>(track).painter, same(painter));
    }
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(_stored.getInt(kSeedColorKey), isNull);
  });

  testWidgets('opening the color editor yields to a manual scroll', (
    tester,
  ) async {
    await _open(tester, size: const Size(390, 430));
    await tester.ensureVisible(_own);
    await tester.tap(_own);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 235));
    final position = Scrollable.of(
      tester.element(find.byType(AccentColorSetting)),
    ).position;
    expect(position.maxScrollExtent, greaterThan(30));
    position.jumpTo(24);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(position.pixels, 24);
  });

  testWidgets('a reduced motion color editor is visible on its first layout', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _open(tester, size: const Size(390, 430));
    await tester.ensureVisible(_own);
    await tester.tap(_own);
    await tester.pump();
    await tester.pump();
    expect(tester.getBottomRight(_field).dy, lessThanOrEqualTo(430));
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
