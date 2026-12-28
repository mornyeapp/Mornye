import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_touch_ink.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopPushButtonScope;
import 'package:mornye/widgets/mornye_page_sheet.dart'
    show MornyePageSheetScope, mornyePageSheetColor;
import 'package:mornye/widgets/settings_form.dart' show MornyeSettingsForm;

/// Buttons answer a press by themselves and take no row's light.
const _plainPress = ButtonStyle(splashFactory: NoSplash.splashFactory);

/// Flutter counterpart of Mornye's iPhone visual system. Reference values come
/// from AccentColor.colorset, Components.swift, PlayerViews.swift and Motion.md
/// in the Mornye project; keep this palette independent of wallpaper colors.
@immutable
class MornyeTheme extends ThemeExtension<MornyeTheme> {
  const MornyeTheme({
    this.chromeSurface,
    this.accent = MornyeAccent.blue,
    this.useSystemFont = false,
    this.fontFamily,
    this.glassClarity = kDefaultMornyeGlassClarity,
    this.glassOutlines = true,
    this.pureBlack = false,
  });

  final Color? chromeSurface;
  final MornyeAccent accent;
  final bool useSystemFont;
  final String? fontFamily;
  final double glassClarity;
  final bool glassOutlines;

  /// AMOLED Dark on a computer: the earlier black window instead of the
  /// graphite one. Phones are black in the dark either way.
  final bool pureBlack;

  static bool pureBlackOf(BuildContext context) =>
      Theme.of(context).extension<MornyeTheme>()?.pureBlack ?? false;

  static double glassClarityOf(BuildContext context) =>
      Theme.of(context).extension<MornyeTheme>()?.glassClarity ??
      kDefaultMornyeGlassClarity;

  // The offscreen glass panel has a MediaQuery but no ancestor View.
  static bool glassReduceMotionOf(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.reduceMotionOf(context);

  static bool glassOutlinesOf(BuildContext context) =>
      Theme.of(context).extension<MornyeTheme>()?.glassOutlines ?? true;

  /// A single translucent fill for controls inside an existing glass surface.
  static Color controlFill(BuildContext context, {bool enabled = true}) {
    final theme = Theme.of(context);
    return theme.colorScheme.onSurface.withValues(
      alpha: enabled ? _fillOpacity(theme.brightness) : 0.04,
    );
  }

  static double _fillOpacity(Brightness brightness) =>
      brightness == Brightness.dark ? 0.10 : 0.07;

  /// Separators blend with their group, keeping definition on pages and sheets.
  static Color metadataDividerColor(BuildContext context) {
    final theme = Theme.of(context);
    return theme.colorScheme.onSurface.withValues(
      alpha: theme.brightness == Brightness.dark ? 0.14 : 0.17,
    );
  }

  /// The glyph of a warning: system orange, not a tone of the accent.
  static Color warningColor(BuildContext context) =>
      CupertinoDynamicColor.resolve(CupertinoColors.systemOrange, context);

  static double chromeOpacity(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.extension<MornyeTheme>()?.chromeSurface != null) return 0.36;
    // Light glass needs more fill to keep dark subtitles readable over black.
    return theme.brightness == Brightness.dark ? 0.60 : 0.70;
  }

  static double navigationOpacity(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.extension<MornyeTheme>()?.chromeSurface != null) return 0.24;
    return theme.brightness == Brightness.dark ? 0.36 : 0.49;
  }

  static const lightAccent = Color.fromRGBO(204, 46, 51, 1);
  // iOS dark systemRed: accent text stays readable on #1C1C1E cells.
  static const darkAccent = Color.fromRGBO(255, 69, 58, 1);

  static Color accentColor(MornyeAccent accent, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final color = switch (accent) {
      MornyeAccent.red => const CupertinoDynamicColor.withBrightness(
        color: lightAccent,
        darkColor: darkAccent,
      ),
      MornyeAccent.orange => CupertinoColors.systemOrange,
      MornyeAccent.green => CupertinoColors.systemGreen,
      MornyeAccent.teal => CupertinoColors.systemTeal,
      MornyeAccent.blue => CupertinoColors.systemBlue,
      MornyeAccent.purple => CupertinoColors.systemPurple,
      MornyeAccent.pink => CupertinoColors.systemPink,
    };
    // Accents also label links and small controls on white surfaces.
    if (!dark && accent == MornyeAccent.green) return const Color(0xff24863d);
    // The system high contrast blue reads navy; this one still clears 4.5:1.
    if (!dark && accent == MornyeAccent.blue) return const Color(0xff0071e3);
    return dark ? color.darkColor : color.highContrastColor;
  }

  /// Labels on a [fill]: white like Apple's while it keeps 3:1. The orange,
  /// green and teal of a dark page are too light for it and take black.
  static Color _labelOn(Color fill) =>
      fill.computeLuminance() <= 0.3 ? Colors.white : Colors.black;

  static final tokens = AppTokens.standard.copyWith(
    radiusBadge: 5,
    radiusThumb: 6,
    radiusCover: 10,
    radiusControl: 12,
    radiusCard: 12,
    radiusSheet: 32,
    coverMini: 38,
    headerExpandedTitleSize: 34,
    headerCollapsedTitleSize: 17,
    motionFast: const Duration(milliseconds: 180),
    motionMedium: const Duration(milliseconds: 220),
    motionSlow: const Duration(milliseconds: 380),
    rowPaddingH: 16,
    rowPaddingV: 10,
    rowPaddingVCompact: 8,
    rowIconGap: 12,
    rowIconDividerIndent: 52,
    rowChevronSize: 18,
    rowMinHeight: 28,
    trackRowPaddingV: 12,
    headerSubtitleSize: 20,
    lyricsLineHeight: 1.3,
    lyricsLinePaddingV: 16,
    playerControlGap: 12,
    dialogInsetH: 24,
  );

  // Theme construction includes seeded color generation and typography. Reuse
  // identical themes across routes; bound artwork-derived variants so browsing
  // many artists cannot grow the cache indefinitely. Platform is part of the
  // key because it controls fonts and route transitions; desktop because it
  // sets the tooltip delay.
  static final _themeCache =
      <
        (
          TargetPlatform,
          bool,
          Brightness,
          Color?,
          MornyeAccent,
          bool,
          String?,
          bool,
        ),
        ThemeData
      >{};
  static final _glassVariants = Expando<ThemeData>();

  static ThemeData build(
    Brightness brightness, {
    Color? chromeSurface,
    MornyeAccent accent = MornyeAccent.blue,
    bool useSystemFont = false,
    String? fontFamily,
    double glassClarity = kDefaultMornyeGlassClarity,
    bool glassOutlines = true,
    bool pureBlack = false,
  }) {
    final key = (
      defaultTargetPlatform,
      isDesktopPlatform,
      brightness,
      chromeSurface,
      accent,
      useSystemFont,
      fontFamily,
      pureBlack,
    );
    var theme = _themeCache.remove(key);
    // Artwork chrome only tints a few roles, so derive it from the base theme.
    theme ??= chromeSurface == null
        ? _build(
            brightness,
            selectedAccent: accent,
            useSystemFont: useSystemFont,
            fontFamily: fontFamily,
            pureBlack: pureBlack,
          )
        : _withChromeSurface(
            build(
              brightness,
              accent: accent,
              useSystemFont: useSystemFont,
              fontFamily: fontFamily,
              pureBlack: pureBlack,
            ),
            chromeSurface,
          );
    if (_themeCache.length >= 16) {
      _themeCache.remove(_themeCache.keys.first);
    }
    _themeCache[key] = theme;
    return _withGlassPreferences(theme, glassClarity, glassOutlines);
  }

  static ThemeData _withChromeSurface(ThemeData theme, Color chromeSurface) {
    final scheme = theme.colorScheme.copyWith(
      surfaceContainerHigh: Color.lerp(chromeSurface, Colors.black, 0.16),
    );
    return theme.copyWith(
      colorScheme: scheme,
      buttonTheme: theme.buttonTheme.copyWith(colorScheme: scheme),
      snackBarTheme: theme.snackBarTheme.copyWith(
        backgroundColor: scheme.surfaceContainerHigh,
      ),
      extensions: [
        for (final extension in theme.extensions.values)
          if (extension is MornyeTheme)
            extension.copyWith(chromeSurface: chromeSurface)
          else
            extension,
      ],
    );
  }

  // Moving the clarity slider only changes the material, not typography or
  // seeded colors. Keep the expensive base theme cached independently, and
  // reuse the last variant so equal preferences keep the same theme identity.
  static ThemeData _withGlassPreferences(
    ThemeData theme,
    double value,
    bool outlines,
  ) {
    final clarity = normalizeMornyeGlassClarity(value);
    bool matches(ThemeData? candidate) {
      final preferences = candidate?.extension<MornyeTheme>();
      return preferences?.glassClarity == clarity &&
          preferences?.glassOutlines == outlines;
    }

    if (matches(theme)) return theme;
    final variant = _glassVariants[theme];
    if (matches(variant)) return variant!;
    return _glassVariants[theme] = theme.copyWith(
      extensions: [
        for (final extension in theme.extensions.values)
          if (extension is MornyeTheme)
            extension.copyWith(glassClarity: clarity, glassOutlines: outlines)
          else
            extension,
      ],
    );
  }

  /// Rebuild local surfaces without losing the user's Mornye preferences.
  static ThemeData fromContext(
    BuildContext context, {
    Brightness? brightness,
    Color? chromeSurface,
  }) {
    final theme = Theme.of(context);
    final preferences = theme.extension<MornyeTheme>();
    return build(
      brightness ?? theme.brightness,
      chromeSurface: chromeSurface,
      accent: preferences?.accent ?? MornyeAccent.blue,
      useSystemFont: preferences?.useSystemFont ?? false,
      fontFamily: preferences?.fontFamily,
      glassClarity: preferences?.glassClarity ?? kDefaultMornyeGlassClarity,
      glassOutlines: preferences?.glassOutlines ?? true,
      pureBlack: preferences?.pureBlack ?? false,
    );
  }

  static ThemeData _build(
    Brightness brightness, {
    required MornyeAccent selectedAccent,
    required bool useSystemFont,
    String? fontFamily,
    bool pureBlack = false,
  }) {
    final dark = brightness == Brightness.dark;
    final accent = accentColor(selectedAccent, brightness);
    final foreground = dark ? Colors.white : Colors.black;
    // Dark desktop windows use the reference app's graphite, not black, so
    // grouped surfaces step lighter than the page instead of darker. Pure
    // black keeps the phone's colors, as computers had before 5.5.
    final desktopDark = dark && isDesktopPlatform && !pureBlack;
    // There, text and glyphs take the system label color, white at 85%
    // (221 on the page); the sidebar's rows stay fully white.
    final label = desktopDark ? const Color(0xd9ffffff) : foreground;
    final surface = desktopDark
        ? const Color(0xff232323)
        : dark
        ? Colors.black
        : Colors.white;
    final grouped = desktopDark
        ? const Color(0xff2c2c2c)
        : dark
        ? const Color(0xff1c1c1e)
        : const Color(0xfff2f2f7);
    final secondary = dark ? const Color(0xff98989f) : const Color(0xff6c6c70);
    // The red of its menus and alerts, not the seed's salmon.
    final error = dark
        ? CupertinoColors.systemRed.darkColor
        : CupertinoColors.systemRed.highContrastColor;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: _labelOn(accent),
          error: error,
          onError: _labelOn(error),
          primaryContainer: grouped,
          onPrimaryContainer: accent,
          secondary: accent,
          onSecondary: _labelOn(accent),
          secondaryContainer: grouped,
          onSecondaryContainer: foreground,
          surface: surface,
          onSurface: label,
          surfaceContainerLowest: surface,
          surfaceContainerLow: grouped,
          surfaceContainer: grouped,
          surfaceContainerHigh: desktopDark
              ? const Color(0xff363636)
              : dark
              ? const Color(0xff2c2c2e)
              : grouped,
          surfaceContainerHighest: desktopDark
              ? const Color(0xff404040)
              : dark
              ? const Color(0xff3a3a3c)
              : const Color(0xffe5e5ea),
          onSurfaceVariant: secondary,
          outline: secondary,
          outlineVariant: dark
              ? const Color(0xff38383a)
              : const Color(0xffc6c6c8),
          surfaceTint: Colors.transparent,
        );
    // Cupertino's font proxies resolve to SF on Apple and the platform fallback
    // elsewhere. Inter remains the default on other platforms unless opted out.
    final apple =
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
    final type = CupertinoThemeData(brightness: brightness).textTheme;
    final text = type.textStyle.copyWith(
      inherit: true,
      color: label,
      fontFamily:
          fontFamily ??
          (apple || useSystemFont ? type.textStyle.fontFamily : 'Inter'),
    );
    final display = type.navLargeTitleTextStyle.copyWith(
      inherit: true,
      color: label,
      fontFamily:
          fontFamily ??
          (apple || useSystemFont
              ? type.navLargeTitleTextStyle.fontFamily
              : 'Inter'),
    );
    // SF's own tracking opens these sizes up, which leaves Inter loose.
    TextStyle heading(double size, double? tracking) => display.copyWith(
      fontSize: size,
      letterSpacing: display.fontFamily == 'Inter' ? -0.02 * size : tracking,
    );
    // Supply complete styles: replacing a Material role with a bare TextStyle
    // loses its system family and retains Material tracking in other roles.
    final typography = TextTheme(
      displayLarge: heading(57, null),
      displayMedium: heading(45, null),
      displaySmall: heading(36, null),
      headlineLarge: heading(34, null),
      headlineMedium: heading(28, 0.36),
      headlineSmall: heading(22, 0.35),
      titleLarge: heading(20, 0.38).copyWith(fontWeight: FontWeight.w600),
      titleMedium: text.copyWith(fontWeight: FontWeight.w500),
      titleSmall: text.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.23,
      ),
      bodyLarge: text,
      bodyMedium: text.copyWith(fontSize: 15, letterSpacing: -0.23),
      bodySmall: text.copyWith(
        fontSize: 13,
        letterSpacing: -0.08,
        color: secondary,
      ),
      labelLarge: text.copyWith(fontWeight: FontWeight.w600),
      labelMedium: text.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.08,
      ),
      labelSmall: text.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.24,
        color: secondary,
      ),
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: surface,
      fontFamily: text.fontFamily,
      // A finger lights a row at once; the plain highlight takes 200 ms.
      splashFactory: isDesktopPlatform
          ? NoSplash.splashFactory
          : MornyeTouchInk.splashFactory,
      splashColor: isDesktopPlatform
          ? null
          : scheme.onSurface.withValues(alpha: _fillOpacity(brightness)),
      highlightColor: isDesktopPlatform ? null : Colors.transparent,
      iconButtonTheme: const IconButtonThemeData(style: _plainPress),
      extensions: <ThemeExtension<dynamic>>[
        MornyeTheme(
          accent: selectedAccent,
          useSystemFont: useSystemFont,
          fontFamily: fontFamily,
          pureBlack: pureBlack,
        ),
        tokens,
      ],
    );
    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    return base.copyWith(
      cupertinoOverrideTheme: text.fontFamily == type.textStyle.fontFamily
          ? null
          : _cupertinoFont(text.fontFamily, accent),
      textTheme: typography,
      primaryTextTheme: typography.apply(
        bodyColor: scheme.onPrimary,
        displayColor: scheme.onPrimary,
      ),
      pageTransitionsTheme: mornyePageTransitionsTheme,
      // Desktop help tags wait for a deliberate hover, as the sidebar rows
      // already do, instead of flashing while the pointer passes.
      tooltipTheme: isDesktopPlatform
          ? const TooltipThemeData(waitDuration: Duration(milliseconds: 800))
          : null,
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: accent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: text.copyWith(fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        color: grouped,
        elevation: 0,
        shape: controlShape,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 0.5,
        space: 0.5,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: accent,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        shape: controlShape,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: controlShape,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        ).merge(_plainPress),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: controlShape).merge(_plainPress),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: controlShape).merge(_plainPress),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: grouped,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: grouped,
        surfaceTintColor: Colors.transparent,
        constraints: const BoxConstraints(maxWidth: 640),
        shape: tokens.sheetShape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: grouped,
        shape: controlShape,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.surfaceContainerHigh,
        contentTextStyle: text.copyWith(fontSize: 15, color: foreground),
        actionTextColor: accent,
        disabledActionTextColor: secondary,
        closeIconColor: foreground,
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
    );
  }

  /// The app's font for text inside Cupertino widgets, which take nothing
  /// from the Material text theme and would show the system's.
  static CupertinoThemeData _cupertinoFont(String? family, Color accent) {
    final type = CupertinoTextThemeData(primaryColor: accent);
    TextStyle font(TextStyle style) => style.copyWith(fontFamily: family);
    return CupertinoThemeData(
      textTheme: type.copyWith(
        textStyle: font(type.textStyle),
        actionTextStyle: font(type.actionTextStyle),
        actionSmallTextStyle: font(type.actionSmallTextStyle),
        tabLabelTextStyle: font(type.tabLabelTextStyle),
        pickerTextStyle: font(type.pickerTextStyle),
        dateTimePickerTextStyle: font(type.dateTimePickerTextStyle),
      ),
    );
  }

  @override
  MornyeTheme copyWith({
    Color? chromeSurface,
    MornyeAccent? accent,
    bool? useSystemFont,
    String? fontFamily,
    double? glassClarity,
    bool? glassOutlines,
    bool? pureBlack,
  }) => MornyeTheme(
    chromeSurface: chromeSurface ?? this.chromeSurface,
    accent: accent ?? this.accent,
    useSystemFont: useSystemFont ?? this.useSystemFont,
    fontFamily: fontFamily ?? this.fontFamily,
    glassClarity: glassClarity ?? this.glassClarity,
    glassOutlines: glassOutlines ?? this.glassOutlines,
    pureBlack: pureBlack ?? this.pureBlack,
  );

  @override
  MornyeTheme lerp(covariant MornyeTheme? other, double t) => MornyeTheme(
    chromeSurface: Color.lerp(chromeSurface, other?.chromeSurface, t),
    accent: t < 0.5 ? accent : other?.accent ?? accent,
    fontFamily: t < 0.5 ? fontFamily : other?.fontFamily,
    useSystemFont: t < 0.5
        ? useSystemFont
        : other?.useSystemFont ?? useSystemFont,
    glassClarity:
        glassClarity +
        ((other?.glassClarity ?? glassClarity) - glassClarity) * t,
    glassOutlines: t < 0.5
        ? glassOutlines
        : other?.glassOutlines ?? glassOutlines,
    pureBlack: t < 0.5 ? pureBlack : other?.pureBlack ?? pureBlack,
  );

  @override
  bool operator ==(Object other) =>
      other is MornyeTheme &&
      other.chromeSurface == chromeSurface &&
      other.accent == accent &&
      other.useSystemFont == useSystemFont &&
      other.fontFamily == fontFamily &&
      other.glassClarity == glassClarity &&
      other.glassOutlines == glassOutlines &&
      other.pureBlack == pureBlack;

  @override
  int get hashCode => Object.hash(
    chromeSurface,
    accent,
    useSystemFont,
    fontFamily,
    glassClarity,
    glassOutlines,
    pureBlack,
  );
}

extension MornyeThemeContext on BuildContext {
  bool get isMornye => Theme.of(this).extension<MornyeTheme>() != null;
}

/// Marks a computer's Settings list. Sheets and dialogs capture the themes
/// they open from; as the nearest one, this hands them the theme outside it.
class _DesktopSettingsScope extends InheritedTheme {
  const _DesktopSettingsScope({required this.outside, required super.child});

  final ThemeData outside;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      Theme(data: outside, child: child);

  @override
  bool updateShouldNotify(_DesktopSettingsScope oldWidget) => false;
}

/// Settings uses iOS's inset grouped surfaces while the music library keeps
/// its artwork-led, plain background. On a computer its groups are gray
/// boxes in the desktop's type instead ([desktopList]).
class MornyeSettingsTheme extends StatelessWidget {
  const MornyeSettingsTheme({super.key, required this.child});

  final Widget child;

  // Reusing the derived theme keeps rebuilds from notifying the whole page.
  static final _themes = Expando<ThemeData>();
  static final _sheetThemes = Expando<ThemeData>();
  static final _desktopThemes = Expando<ThemeData>();

  /// Whether Settings draws as a computer's list here: each group a rounded
  /// gray box of rows parted by hairlines, in the desktop's type.
  static bool desktopList(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_DesktopSettingsScope>() != null;

  /// The widest a computer's Settings page runs, centered in its pane: rows
  /// read across a short line, not across a full-screen window.
  static const double desktopColumnWidth = 1080;

  /// A group's inset from either side of the page on a computer.
  static const double desktopColumnEdge = 20;

  /// The corner radius of a computer's Settings group.
  static const double desktopGroupRadius = 10;

  /// The fill of a computer's Settings group: a step lighter than the page
  /// in the dark, pure black included, and a step darker in the light.
  static Color desktopGroupColor(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Color.alphaBlend(
      theme.colorScheme.onSurface.withValues(alpha: dark ? 0.08 : 0.045),
      theme.scaffoldBackgroundColor,
    );
  }

  static ThemeData _desktopTheme(ThemeData theme) {
    final text = theme.textTheme;
    TextStyle? sized(TextStyle? style, double size, [FontWeight? weight]) =>
        style?.copyWith(
          fontSize: size,
          fontWeight: weight,
          letterSpacing: 0,
          height: 1.25,
        );
    return theme.copyWith(
      // Hairlines that read on a group box's gray as well as on the page.
      colorScheme: theme.colorScheme.copyWith(
        outlineVariant: theme.colorScheme.onSurface.withValues(alpha: 0.1),
      ),
      textTheme: text.copyWith(
        titleLarge: sized(text.titleLarge, 17, FontWeight.w600),
        titleMedium: sized(text.titleMedium, 15, FontWeight.w600),
        titleSmall: sized(text.titleSmall, 13, FontWeight.w600),
        bodyLarge: sized(text.bodyLarge, 15),
        bodyMedium: sized(text.bodyMedium, 13),
        bodySmall: sized(text.bodySmall, 13),
        labelLarge: sized(text.labelLarge, 14),
        labelMedium: sized(text.labelMedium, 12),
      ),
      extensions: [
        for (final extension in theme.extensions.values)
          if (extension is AppTokens)
            extension.copyWith(
              rowPaddingH: 14,
              rowPaddingV: 10,
              rowPaddingVCompact: 9,
              rowMinHeight: 26,
              rowChevronSize: 13,
              minTouchTarget: 28,
            )
          else
            extension,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // The desktop Settings form keeps the window's plain background.
    if (!context.isMornye || MornyeSettingsForm.of(context)) return child;
    final theme = Theme.of(context);
    if (isDesktopPlatform && MornyePageSheetScope.maybeOf(context) == null) {
      // A page inside Settings is already in the list.
      if (desktopList(context)) return child;
      return Theme(
        data: _desktopThemes[theme] ??= _desktopTheme(theme),
        child: _DesktopSettingsScope(
          outside: theme,
          // The pages' own buttons become capsule push buttons.
          child: DesktopPushButtonScope(child: child),
        ),
      );
    }
    final dark = theme.brightness == Brightness.dark;
    // A page sheet sits one level up, so its groups take the next fill.
    final inSheet = MornyePageSheetScope.maybeOf(context) != null;
    final background = inSheet
        ? mornyePageSheetColor(context)
        : dark
        ? Colors.black
        : const Color(0xfff2f2f7);
    final group = dark
        ? (inSheet ? const Color(0xff2c2c2e) : const Color(0xff1c1c1e))
        : Colors.white;
    final themes = inSheet ? _sheetThemes : _themes;
    return Theme(
      data: themes[theme] ??= theme.copyWith(
        scaffoldBackgroundColor: background,
        extensions: [
          for (final extension in theme.extensions.values)
            if (extension is AppTokens)
              extension.copyWith(radiusCard: 24)
            else
              extension,
        ],
        colorScheme: theme.colorScheme.copyWith(
          surface: background,
          surfaceContainer: group,
          // The usual line vanishes on a sheet's lighter groups.
          outlineVariant: dark && inSheet ? const Color(0xff4a4a4d) : null,
        ),
        appBarTheme: theme.appBarTheme.copyWith(backgroundColor: background),
      ),
      child: ColoredBox(color: background, child: child),
    );
  }
}
