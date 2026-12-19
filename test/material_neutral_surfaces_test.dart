import 'dart:typed_data';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/dynamic_color_wrapper.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _dark = {
  'surface': Color(0xFF0F0F11),
  'surfaceDim': Color(0xFF0F0F11),
  'surfaceBright': Color(0xFF34343A),
  'surfaceContainerLowest': Color(0xFF0A0A0B),
  'surfaceContainerLow': Color(0xFF161618),
  'surfaceContainer': Color(0xFF1B1B1E),
  'surfaceContainerHigh': Color(0xFF222225),
  'surfaceContainerHighest': Color(0xFF2B2B2F),
  'onSurface': Color(0xFFEDEDEF),
  'onSurfaceVariant': Color(0xFFA6A6AE),
  'outline': Color(0xFF7A7A82),
  'outlineVariant': Color(0xFF2E2E33),
};

const _light = {
  'surface': Color(0xFFFBFBFC),
  'surfaceDim': Color(0xFFE4E4E8),
  'surfaceBright': Color(0xFFFFFFFF),
  'surfaceContainerLowest': Color(0xFFFFFFFF),
  'surfaceContainerLow': Color(0xFFF4F4F6),
  'surfaceContainer': Color(0xFFEEEEF1),
  'surfaceContainerHigh': Color(0xFFE8E8EC),
  'surfaceContainerHighest': Color(0xFFE1E1E6),
  'onSurface': Color(0xFF18181B),
  'onSurfaceVariant': Color(0xFF5E5E66),
  'outline': Color(0xFF8A8A92),
  'outlineVariant': Color(0xFFD5D5DB),
};

Map<String, Color> _surfaces(ColorScheme s) => {
  'surface': s.surface,
  'surfaceDim': s.surfaceDim,
  'surfaceBright': s.surfaceBright,
  'surfaceContainerLowest': s.surfaceContainerLowest,
  'surfaceContainerLow': s.surfaceContainerLow,
  'surfaceContainer': s.surfaceContainer,
  'surfaceContainerHigh': s.surfaceContainerHigh,
  'surfaceContainerHighest': s.surfaceContainerHighest,
  'onSurface': s.onSurface,
  'onSurfaceVariant': s.onSurfaceVariant,
  'outline': s.outline,
  'outlineVariant': s.outlineVariant,
};

/// Checks the neutral ladder over [source] and that its accents survive.
void _expectNeutral(ColorScheme scheme, ColorScheme source) {
  final dark = scheme.brightness == Brightness.dark;
  final ladder = dark ? _dark : _light;
  expect(_surfaces(scheme), ladder);
  expect(scheme.surfaceTint, Colors.transparent);
  expect(scheme.inverseSurface, ladder['onSurface']);
  expect(scheme.onInverseSurface, ladder['surface']);
  expect(
    scheme.secondaryContainer,
    Color.lerp(
      source.secondaryContainer,
      ladder['surfaceContainerHighest'],
      0.5,
    ),
  );
  expect(scheme.onSecondaryContainer, ladder['onSurface']);
  expect(scheme.primary, source.primary);
  expect(scheme.onPrimary, source.onPrimary);
  expect(scheme.primaryContainer, source.primaryContainer);
  expect(scheme.onPrimaryContainer, source.onPrimaryContainer);
  expect(scheme.secondary, source.secondary);
  expect(scheme.tertiary, source.tertiary);
  expect(scheme.tertiaryContainer, source.tertiaryContainer);
  expect(scheme.error, source.error);
  expect(scheme.errorContainer, source.errorContainer);
}

// A wallpaper palette as Android sends it: five tonal palettes, 13 tones each.
final _wallpaperPrimary = TonalPalette.of(140, 48);
final _palette = Int32List.fromList([
  ..._wallpaperPrimary.asList,
  ...TonalPalette.of(140, 16).asList,
  ...TonalPalette.of(200, 24).asList,
  ...TonalPalette.of(140, 4).asList,
  ...TonalPalette.of(140, 8).asList,
]);

/// The themes [DynamicColorWrapper] builds for [settings].
Future<(ThemeData, ThemeData)> _wrapperThemes(
  WidgetTester tester,
  ThemeSettings settings, {
  DynamicColors? colors,
}) async {
  // The provider reloads the stored settings, so store the same ones.
  SharedPreferences.setMockInitialValues({
    kUseDynamicColorKey: settings.useDynamicColor,
    kUseAmoledKey: settings.useAmoled,
    kThemeStyleKey: settings.style.name,
  });
  late ThemeData light;
  late ThemeData dark;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialThemeSettingsProvider.overrideWithValue(settings),
        initialDynamicColorsProvider.overrideWithValue(colors),
      ],
      child: DynamicColorWrapper(
        builder: (l, d, mode) {
          light = l;
          dark = d;
          return const SizedBox();
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (light, dark);
}

void main() {
  group('neutralSurfaces', () {
    test('AppTheme on a phone builds the neutral ladder itself', () {
      expect(_surfaces(AppTheme.light().colorScheme), _light);
      expect(_surfaces(AppTheme.dark().colorScheme), _dark);
      // A scheme handed in is used as it is: the wrapper prepares it.
      final seed = ColorScheme.fromSeed(seedColor: Colors.blue);
      expect(AppTheme.light(dynamicScheme: seed).colorScheme, seed);
    });

    test('a seed scheme takes the neutral ladder and keeps its accents', () {
      for (final brightness in Brightness.values) {
        final seed = ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: brightness,
        );
        _expectNeutral(AppTheme.neutralSurfaces(seed), seed);
      }
    });

    test('a wallpaper scheme takes the same ladder', () {
      for (final brightness in Brightness.values) {
        // A fake wallpaper scheme: a vibrant pink with a hand-set accent.
        final wallpaper = ColorScheme.fromSeed(
          seedColor: Colors.pink,
          brightness: brightness,
          dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
        ).copyWith(primary: const Color(0xFFC6F192));
        _expectNeutral(AppTheme.neutralSurfaces(wallpaper), wallpaper);
      }
    });
  });

  group('DynamicColorWrapper', () {
    testWidgets('Material seed themes are neutral in both brightnesses', (
      tester,
    ) async {
      final (light, dark) = await _wrapperThemes(
        tester,
        const ThemeSettings(
          useDynamicColor: false,
          style: AppThemeStyle.material,
        ),
      );
      expect(_surfaces(light.colorScheme), _light);
      expect(_surfaces(dark.colorScheme), _dark);
      expect(light.scaffoldBackgroundColor, _light['surface']);
      expect(dark.scaffoldBackgroundColor, _dark['surface']);
      expect(
        light.colorScheme.primary,
        ColorScheme.fromSeed(seedColor: const Color(kDefaultSeedColor)).primary,
      );
    });

    testWidgets('wallpaper colours keep their accent over neutral surfaces', (
      tester,
    ) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, (call) {
        return Future.value(
          call.method == DynamicColorPlugin.methodName ? _palette : null,
        );
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          DynamicColorPlugin.channel,
          null,
        ),
      );
      final colors = DynamicColors.request();
      await colors.settle(const Duration(milliseconds: 100));
      expect(colors.isSettled, isTrue);

      final (light, dark) = await _wrapperThemes(
        tester,
        const ThemeSettings(
          useDynamicColor: true,
          style: AppThemeStyle.material,
        ),
        colors: colors,
      );
      expect(light.colorScheme.primary, Color(_wallpaperPrimary.get(40)));
      _expectNeutral(light.colorScheme, colors.schemes!.light);
      _expectNeutral(dark.colorScheme, colors.schemes!.dark);
    });

    testWidgets('AMOLED still wins with its black page and ladder', (
      tester,
    ) async {
      final (light, dark) = await _wrapperThemes(
        tester,
        const ThemeSettings(
          useDynamicColor: false,
          useAmoled: true,
          style: AppThemeStyle.material,
        ),
      );
      final scheme = dark.colorScheme;
      expect(scheme.surface, Colors.black);
      expect(scheme.onSurface, Colors.white);
      expect(scheme.surfaceContainerLowest, Colors.black);
      expect(scheme.surfaceContainerLow, const Color(0xFF111111));
      expect(scheme.surfaceContainerHighest, const Color(0xFF2A2A2A));
      expect(dark.scaffoldBackgroundColor, Colors.black);
      // The neutral roles AMOLED leaves alone stay neutral.
      expect(scheme.onSurfaceVariant, _dark['onSurfaceVariant']);
      expect(scheme.surfaceTint, Colors.transparent);
      expect(_surfaces(light.colorScheme), _light);
    });

    testWidgets('the Mornye style keeps its own surfaces', (tester) async {
      final (light, dark) = await _wrapperThemes(
        tester,
        const ThemeSettings(
          useDynamicColor: false,
          style: AppThemeStyle.mornye,
        ),
      );
      expect(
        light.colorScheme.surface,
        MornyeTheme.build(Brightness.light).colorScheme.surface,
      );
      expect(
        dark.colorScheme.surface,
        MornyeTheme.build(Brightness.dark).colorScheme.surface,
      );
      expect(dark.colorScheme.surface, isNot(_dark['surface']));
    });
  });

  group('a Material computer keeps the previous look', () {
    setUp(() => debugDesktopPlatformOverride = true);
    tearDown(() => debugDesktopPlatformOverride = null);

    testWidgets('the wrapper keeps the tinted seed schemes', (tester) async {
      final (light, dark) = await _wrapperThemes(
        tester,
        const ThemeSettings(
          useDynamicColor: false,
          style: AppThemeStyle.material,
        ),
      );
      for (final (theme, brightness) in [
        (light, Brightness.light),
        (dark, Brightness.dark),
      ]) {
        final seed = ColorScheme.fromSeed(
          seedColor: const Color(kDefaultSeedColor),
          brightness: brightness,
        );
        expect(theme.colorScheme, seed);
      }
    });

    test('AppTheme keeps the previous type and components', () {
      final plain = ThemeData(
        useMaterial3: true,
        fontFamily: AppTheme.bundledFontFamily,
      ).textTheme;
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final scheme = theme.colorScheme;
        expect(
          scheme,
          ColorScheme.fromSeed(
            seedColor: AppTheme.defaultSeedColor,
            brightness: scheme.brightness,
          ),
        );
        final text = theme.textTheme;
        for (final (style, base) in [
          (text.headlineSmall, plain.headlineSmall),
          (text.titleLarge, plain.titleLarge),
          (text.titleMedium, plain.titleMedium),
        ]) {
          expect(style!.fontSize, base!.fontSize);
          expect(style.fontWeight, base.fontWeight);
          expect(style.letterSpacing, base.letterSpacing);
        }
        expect(theme.chipTheme.selectedColor, scheme.secondaryContainer);
        expect(theme.chipTheme.shape, isA<RoundedRectangleBorder>());
        expect(theme.popupMenuTheme.color, scheme.surfaceContainerLow);
        expect(
          theme.navigationBarTheme.indicatorColor,
          scheme.secondaryContainer,
        );
        expect(theme.appBarTheme.scrolledUnderElevation, 3);
        expect(theme.bottomSheetTheme.backgroundColor, isNull);
        expect(theme.cardTheme.surfaceTintColor, scheme.surfaceTint);
      }
      // Imported fonts keep the theme's default text roles.
      final imported = AppTheme.light(fontFamily: 'Imported').textTheme;
      expect(imported.titleLarge!.fontWeight, isNull);
      expect(imported.titleLarge!.fontSize, isNull);
    });
  });
}
