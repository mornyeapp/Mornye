import 'dart:math' as math;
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

/// The default seed, a warm one and a blue one.
const _seeds = [Color(kDefaultSeedColor), Color(0xFF984061), Color(0xFF0061A4)];

Map<String, Color> _surfaces(ColorScheme s) => {
  'surface': s.surface,
  'surfaceContainerLowest': s.surfaceContainerLowest,
  'surfaceContainerLow': s.surfaceContainerLow,
  'surfaceContainer': s.surfaceContainer,
  'surfaceContainerHigh': s.surfaceContainerHigh,
  'surfaceContainerHighest': s.surfaceContainerHighest,
};

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Checks that [scheme]'s surfaces carry a hue and its text reads on them.
void _expectTinted(ColorScheme scheme) {
  for (final MapEntry(:key, :value) in _surfaces(scheme).entries) {
    if (key == 'surfaceContainerLowest') continue;
    expect(
      Hct.fromInt(value.toARGB32()).chroma,
      greaterThan(1),
      reason: '$key ${scheme.brightness.name}',
    );
  }
  // The quiet fills stand apart from the page.
  expect(scheme.surfaceContainerLow, isNot(scheme.surface));
  for (final (fore, back) in [
    (scheme.onSurface, scheme.surface),
    (scheme.onSurfaceVariant, scheme.surface),
    (scheme.onSurfaceVariant, scheme.surfaceContainerHigh),
    (scheme.onSecondaryContainer, scheme.secondaryContainer),
    (scheme.onPrimaryContainer, scheme.primaryContainer),
    (scheme.primary, scheme.surface),
    (scheme.primary, scheme.surfaceContainer),
  ]) {
    expect(_contrast(fore, back), greaterThanOrEqualTo(4.5));
  }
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
    kSeedColorKey: settings.seedColorValue,
    kUseAmoledKey: settings.useAmoled,
    kSoftLightBackgroundKey: settings.softLightBackground,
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

/// Answers the wallpaper request with [_palette] for one test.
Future<DynamicColors> _wallpaperColors(WidgetTester tester) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, (call) {
    return Future.value(
      call.method == DynamicColorPlugin.methodName ? _palette : null,
    );
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, null),
  );
  final colors = DynamicColors.request();
  await colors.settle(const Duration(milliseconds: 100));
  expect(colors.isSettled, isTrue);
  return colors;
}

void main() {
  group('refreshedScheme', () {
    test('a seed scheme keeps every role, its surfaces tinted', () {
      for (final seed in _seeds) {
        for (final brightness in Brightness.values) {
          final scheme = ColorScheme.fromSeed(
            seedColor: seed,
            brightness: brightness,
          );
          expect(AppTheme.refreshedScheme(scheme), scheme);
          _expectTinted(scheme);
        }
      }
    });

    test('AppTheme on a phone builds the seed scheme itself', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        expect(
          theme.colorScheme,
          ColorScheme.fromSeed(
            seedColor: AppTheme.defaultSeedColor,
            brightness: theme.colorScheme.brightness,
          ),
        );
      }
      // A scheme handed in is used as it is: the wrapper prepares it.
      final seed = ColorScheme.fromSeed(seedColor: Colors.blue);
      expect(AppTheme.light(dynamicScheme: seed).colorScheme, seed);
    });

    test('a scheme whose page matches its low tier takes the base tone', () {
      for (final brightness in Brightness.values) {
        final dark = brightness == Brightness.dark;
        final source = ColorScheme.fromSeed(
          seedColor: Colors.pink,
          brightness: brightness,
        );
        final older = source.copyWith(
          surface: dark ? source.surfaceContainerLow : Colors.white,
        );
        final scheme = AppTheme.refreshedScheme(older);
        expect(scheme.surface, dark ? source.surfaceDim : source.surfaceBright);
        expect(scheme, older.copyWith(surface: scheme.surface));
      }
    });
  });

  group('DynamicColorWrapper', () {
    testWidgets('Material seed themes keep the tinted seed schemes', (
      tester,
    ) async {
      final (light, dark) = await _wrapperThemes(
        tester,
        const ThemeSettings(
          useDynamicColor: false,
          style: AppThemeStyle.material,
        ),
      );
      for (final theme in [light, dark]) {
        final scheme = theme.colorScheme;
        expect(
          scheme,
          ColorScheme.fromSeed(
            seedColor: const Color(kDefaultSeedColor),
            brightness: scheme.brightness,
          ),
        );
        expect(theme.scaffoldBackgroundColor, scheme.surface);
        expect(
          theme.navigationBarTheme.indicatorColor,
          scheme.secondaryContainer,
        );
        expect(
          theme.chipTheme.color!.resolve({WidgetState.selected}),
          scheme.secondaryContainer,
        );
      }
    });

    testWidgets('a wallpaper scheme keeps its roles over its own page tone', (
      tester,
    ) async {
      final colors = await _wallpaperColors(tester);
      final (light, dark) = await _wrapperThemes(
        tester,
        const ThemeSettings(
          useDynamicColor: true,
          style: AppThemeStyle.material,
        ),
        colors: colors,
      );
      expect(light.colorScheme.primary, Color(_wallpaperPrimary.get(40)));
      for (final (theme, source) in [
        (light, colors.schemes!.light),
        (dark, colors.schemes!.dark),
      ]) {
        final scheme = theme.colorScheme;
        expect(scheme, AppTheme.refreshedScheme(source));
        expect(
          scheme.secondaryContainer,
          source.secondaryContainer,
          reason: 'the selected container keeps its colour',
        );
        _expectTinted(scheme);
      }
      // The platform's dark page sits at the low tier's tone; the page moves
      // below it, so the low fills show.
      final platform = colors.schemes!.dark;
      expect(
        _contrast(platform.surface, platform.surfaceContainerLow),
        lessThan(1.05),
      );
      expect(dark.colorScheme.surface, platform.surfaceDim);
      expect(
        _contrast(dark.colorScheme.surface, dark.colorScheme.surfaceContainer),
        greaterThan(1.1),
      );
    });

    for (final seed in [..._seeds, null]) {
      testWidgets(
        'soft light surfaces keep contrast for ${seed ?? 'wallpaper'}',
        (tester) async {
          final colors = seed == null ? await _wallpaperColors(tester) : null;
          final (light, dark) = await _wrapperThemes(
            tester,
            ThemeSettings(
              useDynamicColor: colors != null,
              seedColorValue: seed?.toARGB32() ?? kDefaultSeedColor,
              softLightBackground: true,
            ),
            colors: colors,
          );
          final original = AppTheme.refreshedScheme(
            colors?.schemes?.light ?? ColorScheme.fromSeed(seedColor: seed!),
          );
          final soft = light.colorScheme;
          final surfaces = _surfaces(soft);
          for (final entry in _surfaces(original).entries) {
            expect(
              surfaces[entry.key]!.computeLuminance(),
              lessThan(entry.value.computeLuminance()),
              reason: entry.key,
            );
          }
          expect(surfaces.values.toSet(), hasLength(surfaces.length));
          expect(soft.surfaceBright, soft.surface);
          expect(
            soft.surfaceDim.computeLuminance(),
            lessThan(original.surfaceDim.computeLuminance()),
          );
          expect(light.scaffoldBackgroundColor, soft.surface);
          expect(soft.primary, original.primary);
          expect(soft.onSurface, original.onSurface);
          expect(soft.secondaryContainer, original.secondaryContainer);
          _expectTinted(soft);
          expect(
            dark.colorScheme,
            AppTheme.refreshedScheme(
              colors?.schemes?.dark ??
                  ColorScheme.fromSeed(
                    seedColor: seed!,
                    brightness: Brightness.dark,
                  ),
            ),
          );
        },
      );
    }

    testWidgets('AMOLED keeps its black page and neutral ladder', (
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
      // The accents and the selected container keep the seed's colour.
      final seed = ColorScheme.fromSeed(
        seedColor: const Color(kDefaultSeedColor),
        brightness: Brightness.dark,
      );
      expect(scheme.primary, seed.primary);
      expect(scheme.secondaryContainer, seed.secondaryContainer);
      expect(
        _contrast(scheme.onSecondaryContainer, scheme.secondaryContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(light.colorScheme, AppTheme.light().colorScheme);
    });

    testWidgets('the Mornye style keeps its own surfaces', (tester) async {
      final (light, dark) = await _wrapperThemes(
        tester,
        const ThemeSettings(
          useDynamicColor: false,
          style: AppThemeStyle.mornye,
          softLightBackground: true,
        ),
      );
      expect(
        light.colorScheme,
        MornyeTheme.build(Brightness.light).colorScheme,
      );
      expect(dark.colorScheme, MornyeTheme.build(Brightness.dark).colorScheme);
    });
  });

  test('a phone keeps the framework pointer states and tooltip', () {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      final plain = ThemeData(
        useMaterial3: true,
        brightness: theme.colorScheme.brightness,
      );
      expect(theme.hoverColor, plain.hoverColor);
      expect(theme.focusColor, plain.focusColor);
      expect(theme.tooltipTheme, const TooltipThemeData());
    }
  });

  group('a Material computer takes the refreshed look', () {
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

    testWidgets('a wallpaper scheme takes its base page tone', (tester) async {
      final colors = await _wallpaperColors(tester);
      final (light, dark) = await _wrapperThemes(
        tester,
        const ThemeSettings(
          useDynamicColor: true,
          style: AppThemeStyle.material,
        ),
        colors: colors,
      );
      expect(
        light.colorScheme,
        AppTheme.refreshedScheme(colors.schemes!.light),
      );
      expect(dark.colorScheme, AppTheme.refreshedScheme(colors.schemes!.dark));
    });

    test('AppTheme builds the refreshed type and components', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final scheme = theme.colorScheme;
        expect(
          scheme,
          ColorScheme.fromSeed(
            seedColor: AppTheme.defaultSeedColor,
            brightness: scheme.brightness,
          ),
        );
        expect(theme.textTheme.titleLarge!.fontWeight, FontWeight.w700);
        expect(theme.textTheme.headlineSmall!.fontSize, 26);
        expect(theme.chipTheme.shape, isA<StadiumBorder>());
        expect(
          theme.chipTheme.color!.resolve({WidgetState.selected}),
          scheme.secondaryContainer,
        );
        expect(theme.popupMenuTheme.color, scheme.surfaceContainerHigh);
        expect(
          theme.menuTheme.style!.backgroundColor!.resolve({}),
          scheme.surfaceContainerHigh,
        );
        expect(theme.dialogTheme.backgroundColor, scheme.surfaceContainerHigh);
        expect(theme.dialogTheme.surfaceTintColor, Colors.transparent);
        expect(theme.appBarTheme.scrolledUnderElevation, 0);
        expect(
          theme.bottomSheetTheme.backgroundColor,
          scheme.surfaceContainerLow,
        );
        expect(theme.cardTheme.surfaceTintColor, Colors.transparent);
      }
    });

    test('pointer states and tooltips take the scheme', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final scheme = theme.colorScheme;
        expect(theme.hoverColor, scheme.onSurface.withValues(alpha: 0.08));
        expect(theme.focusColor, scheme.onSurface.withValues(alpha: 0.1));
        final tooltip = theme.tooltipTheme;
        expect(tooltip.waitDuration, const Duration(milliseconds: 500));
        expect(
          (tooltip.decoration! as BoxDecoration).color,
          scheme.inverseSurface,
        );
        expect(tooltip.textStyle!.color, scheme.onInverseSurface);
        expect(tooltip.textStyle!.fontFamily, AppTheme.bundledFontFamily);
        expect(
          _contrast(tooltip.textStyle!.color!, scheme.inverseSurface),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  });
}
