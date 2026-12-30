import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct, SchemeTonalSpot, SchemeVibrant, SchemeExpressive, SchemeFidelity;
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';

class AppTheme {
  static const Color defaultSeedColor = Color(kDefaultSeedColor);

  /// Shared surfaces use one radius scale; actions use round Material shapes.
  static const AppTokens _tokens = AppTokens.standard;

  /// The bundled variable face; its wght and ROND axes stay variable.
  static const String bundledFontFamily = 'Google Sans Flex';

  /// Full ROND for the Expressive brand roles of [bundledFontFamily].
  static const double brandRoundness = 100;

  static const _expressive = StyleVariant.material3Expressive;

  static Typography _typography(ColorScheme scheme) => Typography.material2025(
    platform: defaultTargetPlatform,
    colorScheme: scheme,
  );

  static ColorScheme _seedScheme(Color? seedColor, Brightness brightness) =>
      seedScheme(seedColor ?? defaultSeedColor, brightness);

  // The app, its Appearance picture and the picker ask for the same schemes.
  // Keep the presets in use when a long drag pushes out its earlier colors.
  static final _schemes = <(Color, Brightness, AccentPalette), ColorScheme>{};
  static const _schemeLimit = 96;

  /// The scheme of an accent color. A gray has no hue to build on, so it
  /// gives black and white whatever the [palette].
  static ColorScheme seedScheme(
    Color seed,
    Brightness brightness, {
    AccentPalette palette = AccentPalette.calm,
  }) {
    final key = (seed, brightness, palette);
    final cached = _schemes.remove(key);
    if (cached != null) return _schemes[key] = cached;
    if (_schemes.length >= _schemeLimit) _schemes.remove(_schemes.keys.first);
    return _schemes[key] = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: isGraySeed(seed)
          ? DynamicSchemeVariant.monochrome
          : switch (palette) {
              AccentPalette.calm => DynamicSchemeVariant.tonalSpot,
              AccentPalette.vibrant => DynamicSchemeVariant.vibrant,
              AccentPalette.expressive => DynamicSchemeVariant.expressive,
              AccentPalette.faithful => DynamicSchemeVariant.fidelity,
            },
    );
  }

  /// Material's own limit for a color too gray to be chosen.
  static bool isGraySeed(Color seed) => Hct.fromInt(seed.toARGB32()).chroma < 5;

  /// The four corners of a palette in Appearance. Only the selected
  /// palette needs every color role for the app's theme.
  static ({Color a, Color b, Color c, Color d, Color mark}) paletteSample(
    Color seed,
    Brightness brightness,
    AccentPalette palette,
  ) {
    final dark = brightness == Brightness.dark;
    final full = _schemes[(seed, brightness, palette)];
    if (full != null || isGraySeed(seed)) {
      final scheme = full ?? seedScheme(seed, brightness);
      return (
        a: scheme.primary,
        b: scheme.tertiary,
        c: scheme.primaryContainer,
        d: scheme.tertiaryContainer,
        mark: dark ? scheme.inversePrimary : scheme.primary,
      );
    }
    final create = switch (palette) {
      AccentPalette.calm => SchemeTonalSpot.new,
      AccentPalette.vibrant => SchemeVibrant.new,
      AccentPalette.expressive => SchemeExpressive.new,
      AccentPalette.faithful => SchemeFidelity.new,
    };
    final sample = create(
      sourceColorHct: Hct.fromInt(seed.toARGB32()),
      isDark: dark,
      contrastLevel: 0,
    );
    final primary = Color(sample.primary);
    return (
      a: primary,
      b: Color(sample.tertiary),
      c: Color(sample.primaryContainer),
      d: Color(sample.tertiaryContainer),
      mark: dark ? Color(sample.inversePrimary) : primary,
    );
  }

  /// The refreshed look keeps every role of a seed or wallpaper scheme, so
  /// surfaces carry its hue. Only the page moves to the base tone of its own
  /// container ladder: a wallpaper scheme's older page matches its low tier,
  /// which would hide the quiet fills.
  static ColorScheme refreshedScheme(ColorScheme scheme) => scheme.copyWith(
    surface: scheme.brightness == Brightness.dark
        ? scheme.surfaceDim
        : scheme.surfaceBright,
  );

  static ThemeData light({
    ColorScheme? dynamicScheme,
    Color? seedColor,
    bool useSystemFont = false,
    String? fontFamily,
  }) => _build(
    dynamicScheme ?? _seedScheme(seedColor, Brightness.light),
    useSystemFont: useSystemFont,
    fontFamily: fontFamily,
  );

  static ThemeData dark({
    ColorScheme? dynamicScheme,
    Color? seedColor,
    bool isAmoled = false,
    bool useSystemFont = false,
    String? fontFamily,
  }) => _build(
    dynamicScheme ?? _seedScheme(seedColor, Brightness.dark),
    useSystemFont: useSystemFont,
    fontFamily: fontFamily,
    isAmoled: isAmoled,
  );

  static ThemeData _build(
    ColorScheme scheme, {
    required bool useSystemFont,
    required String? fontFamily,
    bool isAmoled = false,
  }) {
    final family = fontFamily ?? (useSystemFont ? null : bundledFontFamily);
    final textTheme = _expressiveTextTheme(family);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      typography: _typography(scheme),
      iconButtonTheme: const IconButtonThemeData(variant: _expressive),
      pageTransitionsTheme: materialPageTransitionsTheme,
      scaffoldBackgroundColor: isAmoled ? Colors.black : null,
      hoverColor: _hoverColor(scheme),
      focusColor: _focusColor(scheme),
      appBarTheme: _appBarTheme(scheme, family, isAmoled: isAmoled),
      cardTheme: _cardTheme(scheme),
      elevatedButtonTheme: _elevatedButtonTheme,
      filledButtonTheme: _filledButtonTheme,
      outlinedButtonTheme: _outlinedButtonTheme,
      textButtonTheme: _textButtonTheme,
      floatingActionButtonTheme: _fabTheme(scheme),
      inputDecorationTheme: _inputDecorationTheme(scheme),
      listTileTheme: _listTileTheme(scheme),
      dialogTheme: _dialogTheme(scheme),
      bottomSheetTheme: _bottomSheetTheme(scheme),
      navigationBarTheme: _navigationBarTheme(scheme),
      snackBarTheme: _snackBarTheme(scheme, family),
      progressIndicatorTheme: _progressIndicatorTheme(scheme),
      sliderTheme: _sliderTheme(scheme),
      switchTheme: _switchTheme(scheme),
      chipTheme: _chipTheme(scheme, family),
      popupMenuTheme: _popupMenuTheme(scheme),
      menuTheme: _menuTheme(scheme),
      menuButtonTheme: _menuButtonTheme,
      tabBarTheme: _tabBarTheme(scheme, family),
      dividerTheme: _dividerTheme(scheme),
      tooltipTheme: _tooltipTheme(scheme, family),
      scrollbarTheme: _scrollbarTheme(scheme),
      extensions: <ThemeExtension<dynamic>>[
        isDesktopPlatform ? AppTokens.desktop : AppTokens.standard,
      ],
      fontFamily: family,
      fontFamilyFallback: _fontFallback(family),
      textTheme: textTheme,
      primaryTextTheme: textTheme,
    );
  }

  /// Google Sans Flex has no stars, music notes, arrows or check marks, so a
  /// missing symbol takes Inter's, which is bundled and matches it, before the
  /// system font that would clash. Imported and system fonts keep their own.
  static List<String>? _fontFallback(String? family) =>
      family == bundledFontFamily ? const ['Inter'] : null;

  // Display, headline and title roles are the Expressive brand roles, so they
  // take Google Sans Flex's rounded terminals. Body and label roles carry long
  // reading text and small UI labels, where the default cut terminals stay
  // crisper; they keep ROND 0, the M3 Expressive brand and plain split.
  // Only ROND is set: with no wght entry the engine still takes the weight
  // from fontWeight, so a later copyWith(fontWeight: ...) keeps working.
  // Imported and system fonts get no axes.
  static final _roundedRoles = _headingRoles(
    _brandVariations(bundledFontFamily),
  );
  static final _plainRoles = _headingRoles(null);

  static TextTheme _expressiveTextTheme(String? family) =>
      family == bundledFontFamily ? _roundedRoles : _plainRoles;

  static TextTheme _headingRoles(List<FontVariation>? axes) {
    // Headings are bold and tight (about -0.02em); body and label roles keep
    // the M3 scale.
    TextStyle heading(double size, {double? height, double? tracking}) =>
        TextStyle(
          fontSize: size,
          height: height == null ? null : height / size,
          fontWeight: FontWeight.w700,
          letterSpacing: tracking ?? -0.02 * size,
          fontVariations: axes,
        );
    TextStyle title(FontWeight weight) =>
        TextStyle(fontWeight: weight, fontVariations: axes);
    final roles = TextTheme(
      displayLarge: heading(57),
      displayMedium: heading(45),
      displaySmall: heading(36),
      headlineLarge: heading(32),
      headlineMedium: heading(28),
      headlineSmall: heading(26, height: 32, tracking: -0.4),
      titleLarge: heading(20, height: 26, tracking: -0.2),
      titleMedium: title(FontWeight.w600),
      titleSmall: title(FontWeight.w600),
    );
    return roles.copyWith(
      displayLargeEmphasized: roles.displayLarge,
      displayMediumEmphasized: roles.displayMedium,
      displaySmallEmphasized: roles.displaySmall,
      headlineLargeEmphasized: roles.headlineLarge,
      headlineMediumEmphasized: roles.headlineMedium,
      headlineSmallEmphasized: roles.headlineSmall,
      titleLargeEmphasized: roles.titleLarge,
      titleMediumEmphasized: title(FontWeight.w700),
      titleSmallEmphasized: title(FontWeight.w700),
    );
  }

  // A component given its own text style takes nothing from the text theme,
  // so each style below names the family, and a title role its roundness.
  static List<FontVariation>? _brandVariations(String? family) =>
      family == bundledFontFamily
      ? const [FontVariation('ROND', brandRoundness)]
      : null;

  static AppBarTheme _appBarTheme(
    ColorScheme scheme,
    String? family, {
    bool isAmoled = false,
  }) => AppBarTheme(
    // The bar is flat: content scrolls under the page colour.
    elevation: 0,
    scrolledUnderElevation: 0,
    backgroundColor: isAmoled ? Colors.black : scheme.surface,
    foregroundColor: scheme.onSurface,
    surfaceTintColor: Colors.transparent,
    centerTitle: true,
    titleTextStyle: TextStyle(
      color: scheme.onSurface,
      fontSize: 22,
      fontWeight: FontWeight.w500,
      fontFamily: family,
      fontVariations: _brandVariations(family),
    ),
    systemOverlayStyle: SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: scheme.brightness == Brightness.dark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarColor: isAmoled
          ? Colors.black
          : scheme.surfaceContainer,
      systemNavigationBarIconBrightness: scheme.brightness == Brightness.dark
          ? Brightness.light
          : Brightness.dark,
    ),
  );

  static CardThemeData _cardTheme(ColorScheme scheme) => CardThemeData(
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(_tokens.radiusCard),
    ),
    color: scheme.surfaceContainerLow,
    surfaceTintColor: Colors.transparent,
  );

  static const _buttonPadding = EdgeInsets.symmetric(
    horizontal: 24,
    vertical: 12,
  );

  static final _elevatedButtonTheme = ElevatedButtonThemeData(
    variant: _expressive,
    style: ElevatedButton.styleFrom(elevation: 1, padding: _buttonPadding),
  );

  static final _filledButtonTheme = FilledButtonThemeData(
    variant: _expressive,
    style: FilledButton.styleFrom(padding: _buttonPadding),
  );

  static final _outlinedButtonTheme = OutlinedButtonThemeData(
    variant: _expressive,
    style: OutlinedButton.styleFrom(padding: _buttonPadding),
  );

  static final _textButtonTheme = TextButtonThemeData(
    variant: _expressive,
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    ),
  );

  static FloatingActionButtonThemeData _fabTheme(ColorScheme scheme) =>
      FloatingActionButtonThemeData(
        variant: _expressive,
        elevation: 3,
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
      );

  // Fields match AppSearchField: a borderless pill on a single line (the
  // sheet radius is half a 56dp field), a rounded box when multi-line.
  static InputDecorationTheme _inputDecorationTheme(ColorScheme scheme) {
    final radius = BorderRadius.circular(_tokens.radiusSheet);
    return InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: scheme.error, width: 1),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    );
  }

  static ListTileThemeData _listTileTheme(ColorScheme scheme) =>
      ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_tokens.radiusControl),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      );

  // Caps modal sheet width on tablets/landscape (no effect on phones, whose
  // screens are narrower); Flutter centers the sheet when narrower than the
  // screen. The shape is set here so no call site has to repeat it: every
  // sheet inherits the token radius.
  static BottomSheetThemeData _bottomSheetTheme(ColorScheme scheme) =>
      BottomSheetThemeData(
        constraints: const BoxConstraints(maxWidth: 640),
        shape: _tokens.sheetShape,
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
      );

  static DialogThemeData _dialogTheme(ColorScheme scheme) => DialogThemeData(
    elevation: 6,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(_tokens.radiusSheet),
    ),
    backgroundColor: scheme.surfaceContainerHigh,
    surfaceTintColor: Colors.transparent,
  );

  // Navigation keeps its container tier on AMOLED too, so the bar stays apart
  // from the black page. The indicator is the scheme's selected container.
  static NavigationBarThemeData _navigationBarTheme(ColorScheme scheme) =>
      NavigationBarThemeData(
        elevation: 0,
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        surfaceTintColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      );

  static SnackBarThemeData _snackBarTheme(ColorScheme scheme, String? family) =>
      SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_tokens.radiusControl),
        ),
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: scheme.onInverseSurface,
          fontFamily: family,
          fontSize: 15,
          height: 1.35,
          fontWeight: FontWeight.w600,
        ),
      );

  static ProgressIndicatorThemeData _progressIndicatorTheme(
    ColorScheme scheme,
  ) => ProgressIndicatorThemeData(
    color: scheme.primary,
    linearTrackColor: scheme.surfaceContainerHighest,
    circularTrackColor: scheme.surfaceContainerHighest,
  );

  static SliderThemeData _sliderTheme(ColorScheme scheme) => SliderThemeData(
    activeTrackColor: scheme.primary,
    inactiveTrackColor: scheme.secondaryContainer,
    thumbColor: scheme.primary,
  );

  static SwitchThemeData _switchTheme(ColorScheme scheme) => SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return scheme.onPrimary;
      }
      return scheme.outline;
    }),
    trackColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return scheme.primary;
      }
      return scheme.surfaceContainerHighest;
    }),
    thumbIcon: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.selected)) {
        return Icon(Icons.check, color: scheme.primary);
      }
      return null;
    }),
  );

  // Menus take the M3 Expressive menu shape and lift, on the high tier,
  // apart from the page.
  static PopupMenuThemeData _popupMenuTheme(ColorScheme scheme) =>
      PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_tokens.radiusControl),
        ),
        menuPadding: const EdgeInsets.symmetric(vertical: 8),
      );

  // Anchored menus share the popup skin; items sit 4dp in from the edge with
  // rounded corners.
  static MenuThemeData _menuTheme(ColorScheme scheme) => MenuThemeData(
    style: MenuStyle(
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      elevation: const WidgetStatePropertyAll(3),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_tokens.radiusControl),
        ),
      ),
    ),
  );

  static final MenuButtonThemeData _menuButtonTheme = MenuButtonThemeData(
    style: MenuItemButton.styleFrom(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_tokens.radiusCover),
      ),
    ),
  );

  static TabBarThemeData _tabBarTheme(ColorScheme scheme, String? family) {
    // Keep selected and unselected font metrics and variable-font axes
    // identical so tab transitions interpolate only color instead of
    // re-rasterizing glyph atlases on every frame.
    final labelStyle = TextStyle(
      fontWeight: FontWeight.w600,
      fontFamily: family,
      fontVariations: _brandVariations(family),
    );
    return TabBarThemeData(
      indicatorSize: TabBarIndicatorSize.label,
      indicator: UnderlineTabIndicator(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        borderSide: BorderSide(color: scheme.primary, width: 3),
      ),
      labelStyle: labelStyle,
      unselectedLabelStyle: labelStyle,
    );
  }

  // Chips are pills: a low fill at rest and the scheme's selected container
  // when chosen, as Material 3 filter chips.
  static ChipThemeData _chipTheme(ColorScheme scheme, String? family) =>
      ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide.none,
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        color: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return scheme.onSurface.withValues(alpha: 0.05);
          }
          return states.contains(WidgetState.selected)
              ? scheme.secondaryContainer
              : scheme.surfaceContainerLow;
        }),
        labelStyle: TextStyle(
          fontFamily: family,
          fontFamilyFallback: _fontFallback(family),
          fontSize: 14,
          height: 20 / 14,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.1,
          color: WidgetStateColor.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return scheme.onSurface.withValues(alpha: 0.38);
            }
            return states.contains(WidgetState.selected)
                ? scheme.onSecondaryContainer
                : scheme.onSurfaceVariant;
          }),
        ),
      );

  static DividerThemeData _dividerTheme(ColorScheme scheme) =>
      DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1);

  // A pointer window shows the M3 hover and focus state layers in the
  // scheme's content colour; touch screens keep the framework's.
  static Color? _hoverColor(ColorScheme scheme) =>
      isDesktopPlatform ? scheme.onSurface.withValues(alpha: 0.08) : null;

  static Color? _focusColor(ColorScheme scheme) =>
      isDesktopPlatform ? scheme.onSurface.withValues(alpha: 0.1) : null;

  /// Desktop hover waits half a second before a tooltip shows, the initial
  /// tooltip delay of the Windows and Linux toolkits, so sweeping across the
  /// rail or the player bar does not flash a string of labels. The tip is
  /// the M3 plain tooltip: the inverse surface and the small body role.
  static TooltipThemeData? _tooltipTheme(ColorScheme scheme, String? family) =>
      isDesktopPlatform
      ? TooltipThemeData(
          waitDuration: const Duration(milliseconds: 500),
          decoration: BoxDecoration(
            color: scheme.inverseSurface,
            borderRadius: BorderRadius.circular(4),
          ),
          textStyle: TextStyle(
            color: scheme.onInverseSurface,
            fontFamily: family,
            fontFamilyFallback: _fontFallback(family),
            fontSize: 12,
            height: 16 / 12,
            fontWeight: FontWeight.w400,
            letterSpacing: 0.4,
          ),
        )
      : null;

  /// A computer's scrollbar thumb rests thin and grows under the pointer or
  /// while dragged, darkening in the scheme's content colour.
  static ScrollbarThemeData? _scrollbarTheme(ColorScheme scheme) {
    if (!isDesktopPlatform) return null;
    final dark = scheme.brightness == Brightness.dark;
    return ScrollbarThemeData(
      thickness: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.dragged)
            ? 12
            : 8,
      ),
      thumbColor: WidgetStateProperty.resolveWith((states) {
        final alpha = states.contains(WidgetState.dragged)
            ? (dark ? 0.75 : 0.6)
            : states.contains(WidgetState.hovered)
            ? (dark ? 0.65 : 0.5)
            : (dark ? 0.3 : 0.1);
        return scheme.onSurface.withValues(alpha: alpha);
      }),
    );
  }
}
