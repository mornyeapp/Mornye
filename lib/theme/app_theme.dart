import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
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

  /// Whether the refreshed Material look applies: phones and tablets. A
  /// computer keeps the previous look for now.
  static bool get refreshed => !isDesktopPlatform;

  static ColorScheme _seedScheme(
    Color? seedColor,
    Brightness brightness,
    bool refresh,
  ) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor ?? defaultSeedColor,
      brightness: brightness,
    );
    return refresh ? neutralSurfaces(scheme) : scheme;
  }

  /// Neutral surface ladders of the refreshed look: hue-free pages and
  /// containers, so artwork and the accent are the only colour on screen.
  static const _neutralDark = (
    surface: Color(0xFF0F0F11),
    surfaceBright: Color(0xFF34343A),
    surfaceDim: Color(0xFF0F0F11),
    surfaceContainerLowest: Color(0xFF0A0A0B),
    surfaceContainerLow: Color(0xFF161618),
    surfaceContainer: Color(0xFF1B1B1E),
    surfaceContainerHigh: Color(0xFF222225),
    surfaceContainerHighest: Color(0xFF2B2B2F),
    onSurface: Color(0xFFEDEDEF),
    onSurfaceVariant: Color(0xFFA6A6AE),
    outline: Color(0xFF7A7A82),
    outlineVariant: Color(0xFF2E2E33),
  );
  static const _neutralLight = (
    surface: Color(0xFFFBFBFC),
    surfaceBright: Color(0xFFFFFFFF),
    surfaceDim: Color(0xFFE4E4E8),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF4F4F6),
    surfaceContainer: Color(0xFFEEEEF1),
    surfaceContainerHigh: Color(0xFFE8E8EC),
    surfaceContainerHighest: Color(0xFFE1E1E6),
    onSurface: Color(0xFF18181B),
    onSurfaceVariant: Color(0xFF5E5E66),
    outline: Color(0xFF8A8A92),
    outlineVariant: Color(0xFFD5D5DB),
  );

  /// Replaces the surface roles of a seed or wallpaper scheme with the
  /// neutral ladder. Accent, container and error roles keep their hue.
  static ColorScheme neutralSurfaces(ColorScheme scheme) {
    final ladder = scheme.brightness == Brightness.dark
        ? _neutralDark
        : _neutralLight;
    return scheme.copyWith(
      surface: ladder.surface,
      surfaceBright: ladder.surfaceBright,
      surfaceDim: ladder.surfaceDim,
      surfaceContainerLowest: ladder.surfaceContainerLowest,
      surfaceContainerLow: ladder.surfaceContainerLow,
      surfaceContainer: ladder.surfaceContainer,
      surfaceContainerHigh: ladder.surfaceContainerHigh,
      surfaceContainerHighest: ladder.surfaceContainerHighest,
      onSurface: ladder.onSurface,
      onSurfaceVariant: ladder.onSurfaceVariant,
      outline: ladder.outline,
      outlineVariant: ladder.outlineVariant,
      surfaceTint: Colors.transparent,
      // Tonal buttons keep a trace of the accent but read as neutral.
      secondaryContainer: Color.lerp(
        scheme.secondaryContainer,
        ladder.surfaceContainerHighest,
        0.5,
      ),
      onSecondaryContainer: ladder.onSurface,
      inverseSurface: ladder.onSurface,
      onInverseSurface: ladder.surface,
    );
  }

  static ThemeData light({
    ColorScheme? dynamicScheme,
    Color? seedColor,
    bool useSystemFont = false,
    String? fontFamily,
  }) {
    final refresh = refreshed;
    final scheme =
        dynamicScheme ?? _seedScheme(seedColor, Brightness.light, refresh);
    final family = fontFamily ?? (useSystemFont ? null : bundledFontFamily);
    final textTheme = _expressiveTextTheme(family, refresh);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      pageTransitionsTheme: materialPageTransitionsTheme,
      appBarTheme: _appBarTheme(scheme, family, refresh: refresh),
      cardTheme: _cardTheme(scheme, refresh),
      elevatedButtonTheme: _elevatedButtonTheme(scheme),
      filledButtonTheme: _filledButtonTheme(scheme),
      outlinedButtonTheme: _outlinedButtonTheme(scheme),
      textButtonTheme: _textButtonTheme(scheme),
      floatingActionButtonTheme: _fabTheme(scheme),
      inputDecorationTheme: _inputDecorationTheme(scheme, refresh),
      listTileTheme: _listTileTheme(scheme),
      dialogTheme: _dialogTheme(scheme, refresh),
      bottomSheetTheme: _bottomSheetTheme(scheme, refresh),
      navigationBarTheme: _navigationBarTheme(scheme, refresh: refresh),
      snackBarTheme: _snackBarTheme(scheme, family),
      progressIndicatorTheme: _progressIndicatorTheme(scheme),
      sliderTheme: _sliderTheme(scheme),
      switchTheme: _switchTheme(scheme),
      chipTheme: _chipTheme(scheme, family, refresh),
      popupMenuTheme: _popupMenuTheme(scheme, refresh),
      menuTheme: _menuTheme(scheme, refresh),
      menuButtonTheme: _menuButtonTheme,
      tabBarTheme: _tabBarTheme(scheme, family),
      dividerTheme: _dividerTheme(scheme),
      tooltipTheme: _tooltipTheme,
      extensions: <ThemeExtension<dynamic>>[
        isDesktopPlatform ? AppTokens.desktop : AppTokens.standard,
      ],
      fontFamily: family,
      fontFamilyFallback: _fontFallback(family),
      textTheme: textTheme,
      primaryTextTheme: textTheme,
    );
  }

  static ThemeData dark({
    ColorScheme? dynamicScheme,
    Color? seedColor,
    bool isAmoled = false,
    bool useSystemFont = false,
    String? fontFamily,
  }) {
    final refresh = refreshed;
    final scheme =
        dynamicScheme ?? _seedScheme(seedColor, Brightness.dark, refresh);
    final family = fontFamily ?? (useSystemFont ? null : bundledFontFamily);
    final textTheme = _expressiveTextTheme(family, refresh);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      pageTransitionsTheme: materialPageTransitionsTheme,
      scaffoldBackgroundColor: isAmoled ? Colors.black : null,
      appBarTheme: _appBarTheme(
        scheme,
        family,
        isAmoled: isAmoled,
        refresh: refresh,
      ),
      cardTheme: _cardTheme(scheme, refresh),
      elevatedButtonTheme: _elevatedButtonTheme(scheme),
      filledButtonTheme: _filledButtonTheme(scheme),
      outlinedButtonTheme: _outlinedButtonTheme(scheme),
      textButtonTheme: _textButtonTheme(scheme),
      floatingActionButtonTheme: _fabTheme(scheme),
      inputDecorationTheme: _inputDecorationTheme(scheme, refresh),
      listTileTheme: _listTileTheme(scheme),
      dialogTheme: _dialogTheme(scheme, refresh),
      bottomSheetTheme: _bottomSheetTheme(scheme, refresh),
      navigationBarTheme: _navigationBarTheme(
        scheme,
        isAmoled: isAmoled,
        refresh: refresh,
      ),
      snackBarTheme: _snackBarTheme(scheme, family),
      progressIndicatorTheme: _progressIndicatorTheme(scheme),
      sliderTheme: _sliderTheme(scheme),
      switchTheme: _switchTheme(scheme),
      chipTheme: _chipTheme(scheme, family, refresh),
      popupMenuTheme: _popupMenuTheme(scheme, refresh),
      menuTheme: _menuTheme(scheme, refresh),
      menuButtonTheme: _menuButtonTheme,
      tabBarTheme: _tabBarTheme(scheme, family),
      dividerTheme: _dividerTheme(scheme),
      tooltipTheme: _tooltipTheme,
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
  static TextTheme? _expressiveTextTheme(String? family, bool refresh) {
    final axes = _brandVariations(family);
    if (!refresh) {
      if (axes == null) return null;
      final rounded = TextStyle(fontVariations: axes);
      return TextTheme(
        displayLarge: rounded,
        displayMedium: rounded,
        displaySmall: rounded,
        headlineLarge: rounded,
        headlineMedium: rounded,
        headlineSmall: rounded,
        titleLarge: rounded,
        titleMedium: rounded,
        titleSmall: rounded,
      );
    }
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
    return TextTheme(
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
    required bool refresh,
  }) => AppBarTheme(
    // The refreshed bar is flat: content scrolls under the page colour.
    elevation: 0,
    scrolledUnderElevation: refresh || isAmoled ? 0 : 3,
    backgroundColor: isAmoled ? Colors.black : scheme.surface,
    foregroundColor: scheme.onSurface,
    surfaceTintColor: refresh || isAmoled
        ? Colors.transparent
        : scheme.surfaceTint,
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

  static CardThemeData _cardTheme(ColorScheme scheme, bool refresh) =>
      CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_tokens.radiusCard),
        ),
        color: scheme.surfaceContainerLow,
        surfaceTintColor: refresh ? Colors.transparent : scheme.surfaceTint,
      );

  static ElevatedButtonThemeData _elevatedButtonTheme(ColorScheme scheme) =>
      ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 1,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        ),
      );

  static FilledButtonThemeData _filledButtonTheme(ColorScheme scheme) =>
      FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        ),
      );

  static OutlinedButtonThemeData _outlinedButtonTheme(ColorScheme scheme) =>
      OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        ),
      );

  static TextButtonThemeData _textButtonTheme(ColorScheme scheme) =>
      TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        ),
      );

  static FloatingActionButtonThemeData _fabTheme(ColorScheme scheme) =>
      FloatingActionButtonThemeData(
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_tokens.radiusControl),
        ),
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
      );

  // Refreshed fields match AppSearchField: a borderless pill on a single line
  // (the sheet radius is half a 56dp field), a rounded box when multi-line.
  static InputDecorationTheme _inputDecorationTheme(
    ColorScheme scheme,
    bool refresh,
  ) {
    final radius = BorderRadius.circular(
      refresh ? _tokens.radiusSheet : _tokens.radiusControl,
    );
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
  static BottomSheetThemeData _bottomSheetTheme(
    ColorScheme scheme,
    bool refresh,
  ) => BottomSheetThemeData(
    constraints: const BoxConstraints(maxWidth: 640),
    shape: _tokens.sheetShape,
    backgroundColor: refresh ? scheme.surfaceContainerLow : null,
    surfaceTintColor: refresh ? Colors.transparent : null,
  );

  static DialogThemeData _dialogTheme(ColorScheme scheme, bool refresh) =>
      DialogThemeData(
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_tokens.radiusSheet),
        ),
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: refresh ? Colors.transparent : scheme.surfaceTint,
      );

  // Navigation keeps its container tier on AMOLED too, so the bar stays apart
  // from the black page; refreshed, the indicator and content stay neutral.
  static NavigationBarThemeData _navigationBarTheme(
    ColorScheme scheme, {
    bool isAmoled = false,
    required bool refresh,
  }) {
    if (!refresh) {
      return NavigationBarThemeData(
        elevation: 0,
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        surfaceTintColor: isAmoled ? Colors.transparent : scheme.surfaceTint,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      );
    }
    return NavigationBarThemeData(
      elevation: 0,
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.surfaceContainerHighest,
      surfaceTintColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? scheme.onSurface
              : scheme.onSurfaceVariant,
        ),
      ),
    );
  }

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

  // Menus take the M3 Expressive menu shape and lift, on the low tier as
  // M3EMenuPopup; refreshed, on the high tier, apart from the neutral page.
  static PopupMenuThemeData _popupMenuTheme(ColorScheme scheme, bool refresh) =>
      PopupMenuThemeData(
        color: refresh
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_tokens.radiusControl),
        ),
        menuPadding: const EdgeInsets.symmetric(vertical: 8),
      );

  // Anchored menus share the popup skin; items sit 4dp in from the edge with
  // rounded corners.
  static MenuThemeData _menuTheme(ColorScheme scheme, bool refresh) =>
      MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(
            refresh ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow,
          ),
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

  // Refreshed chips are quiet pills: a low fill at rest and the inverse pill
  // when selected.
  static ChipThemeData _chipTheme(
    ColorScheme scheme,
    String? family,
    bool refresh,
  ) => !refresh
      ? ChipThemeData(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_tokens.radiusCard),
          ),
          backgroundColor: scheme.surfaceContainerLow,
          selectedColor: scheme.secondaryContainer,
        )
      : ChipThemeData(
          shape: const StadiumBorder(),
          side: BorderSide.none,
          showCheckmark: false,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          color: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return scheme.onSurface.withValues(alpha: 0.12);
            }
            return states.contains(WidgetState.selected)
                ? scheme.onSurface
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
                  ? scheme.surface
                  : scheme.onSurfaceVariant;
            }),
          ),
        );

  static DividerThemeData _dividerTheme(ColorScheme scheme) =>
      DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1);

  /// Desktop hover waits half a second before a tooltip shows, the initial
  /// tooltip delay of the Windows and Linux toolkits, so sweeping across the
  /// rail or the player bar does not flash a string of labels.
  static TooltipThemeData? get _tooltipTheme => isDesktopPlatform
      ? const TooltipThemeData(waitDuration: Duration(milliseconds: 500))
      : null;
}
