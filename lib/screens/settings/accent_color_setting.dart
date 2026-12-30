import 'dart:async';
import 'dart:math' show max, min;

import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/color_code.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/color_track_slider.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressGive;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// The accent colors the app offers.
const accentPresets = [
  Color(0xFF1DB954),
  Color(0xFF6750A4),
  Color(0xFF0061A4),
  Color(0xFF006E1C),
  Color(0xFFBA1A1A),
  Color(0xFF984061),
  Color(0xFF7D5260),
  Color(0xFF006874),
];

/// The accent that gives black and white.
const accentGray = Color(0xFF808080);

/// Whether [value] is a color of the person's own.
bool isOwnAccent(int value) =>
    value != accentGray.toARGB32() &&
    !accentPresets.any((color) => color.toARGB32() == value);

/// The rows of the Color group in Material: the wallpaper's colors, or an
/// accent and the palette that grows out of it.
class AccentColorSetting extends ConsumerStatefulWidget {
  const AccentColorSetting({super.key});

  @override
  ConsumerState<AccentColorSetting> createState() => _AccentColorSettingState();
}

class _AccentColorSettingState extends ConsumerState<AccentColorSetting> {
  /// The person's own color is open but still equals one the app offers.
  bool _ownOpen = false;
  bool _palettePicked = false;
  final _ownRow = GlobalKey();

  void _openOwn(ThemeSettings theme) {
    if (_ownOpen || isOwnAccent(theme.seedColorValue)) return;
    setState(() => _ownOpen = true);
    if (theme.customSeedColorValue != 0) {
      ref
          .read(themeProvider.notifier)
          .setSeedColor(Color(theme.customSeedColorValue));
    }
    // Once open, all of the row comes into view.
    Future.delayed(const Duration(milliseconds: 320), () {
      final row = _ownRow.currentContext;
      if (!mounted || row == null || !row.mounted) return;
      Scrollable.ensureVisible(
        row,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        curve: Curves.easeInOutCubicEmphasized,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  void _pick(ThemeSettings theme, Color color) {
    setState(() => _ownOpen = false);
    final themes = ref.read(themeProvider.notifier);
    // A color from the first run waits on the first tile from now on.
    if (isOwnAccent(theme.seedColorValue)) {
      unawaited(themes.setCustomSeedColor(theme.seedColor, save: false));
    }
    unawaited(themes.setSeedColor(color));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = ref.watch(themeProvider);
    final themes = ref.read(themeProvider.notifier);
    final own = _ownOpen || isOwnAccent(theme.seedColorValue);
    const inset = EdgeInsets.all(16);
    return SettingsRevealGroup(
      children: [
        SettingsSwitchItem(
          icon: Icons.wallpaper,
          title: l10n.appearanceDynamicColor,
          subtitle: l10n.appearanceDynamicColorSubtitle,
          value: theme.useDynamicColor,
          onChanged: themes.setUseDynamicColor,
        ),
        // Above the colors: the row below them grows and shrinks with the
        // palette, and these choices must stay under the finger.
        SettingsReveal(
          visible: !theme.useDynamicColor,
          label: l10n.appearancePalette,
          child: Padding(
            padding: inset,
            child: _Palettes(
              theme: theme,
              onSelected: (palette) {
                _palettePicked = true;
                themes.setAccentPalette(palette);
              },
            ),
          ),
        ),
        SettingsReveal(
          visible: !theme.useDynamicColor,
          label: l10n.appearanceOwnColor,
          child: Padding(
            padding: inset,
            child: _Swatches(
              theme: theme,
              ownOpen: own,
              onOwn: () => _openOwn(theme),
              onSelected: (color) => _pick(theme, color),
            ),
          ),
        ),
        SettingsReveal(
          visible: !theme.useDynamicColor && own,
          label: l10n.appearanceOwnColor,
          child: Padding(
            padding: inset,
            child: _OwnColor(
              key: _ownRow,
              onCode: () {
                // Someone with a code wants that color, not a softer one.
                if (!_palettePicked &&
                    theme.accentPalette == AccentPalette.calm) {
                  themes.setAccentPalette(AccentPalette.faithful);
                }
              },
            ),
          ),
        ),
      ],
    );
  }
}

const double _tile = 64;
const double _gap = 12;

final _schemes = <(int, Brightness, AccentPalette), ColorScheme>{};

/// Kept, since the tiles draw again on every frame of a theme change.
ColorScheme _schemeOf(BuildContext context, Color seed, AccentPalette palette) {
  final brightness = Theme.of(context).brightness;
  if (_schemes.length > 160) _schemes.clear();
  return _schemes[(seed.toARGB32(), brightness, palette)] ??=
      AppTheme.seedScheme(seed, brightness, palette: palette);
}

/// The accents: the person's own first, then the ones the app offers, black
/// and white last.
class _Swatches extends StatelessWidget {
  const _Swatches({
    required this.theme,
    required this.ownOpen,
    required this.onOwn,
    required this.onSelected,
  });

  final ThemeSettings theme;
  final bool ownOpen;
  final VoidCallback onOwn;
  final ValueChanged<Color> onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const count = 10;
      // A wide page fits them all when they stand a little closer.
      final fitting = (constraints.maxWidth - count * _tile) / (count - 1);
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: _tiles(context, fitting < 6 ? _gap : min(fitting, _gap)),
      );
    },
  );

  Widget _tiles(BuildContext context, double gap) {
    final l10n = context.l10n;
    // Opened for the first time it starts from the color in use.
    final own = ownOpen ? theme.seedColorValue : theme.customSeedColorValue;
    return Row(
      spacing: gap,
      children: [
        _Tile(
          key: const ValueKey('accent-own'),
          label: l10n.appearanceOwnColor,
          selected: ownOpen,
          onTap: onOwn,
          quarters: own == 0 ? null : _quarters(context, Color(own)),
        ),
        for (final color in [...accentPresets, accentGray])
          _Tile(
            label: color == accentGray
                ? l10n.appearanceBlackAndWhite
                : l10n.appearanceSelectAccentColor(colorCode(color)),
            selected: !ownOpen && color.toARGB32() == theme.seedColorValue,
            onTap: () => onSelected(color),
            quarters: _quarters(context, color),
          ),
      ],
    );
  }

  _Quarters _quarters(BuildContext context, Color seed) {
    final scheme = _schemeOf(context, seed, theme.accentPalette);
    return (
      a: scheme.primaryContainer,
      b: scheme.tertiaryContainer,
      c: scheme.secondaryContainer,
      d: scheme.surfaceContainer,
      mark: _mark(scheme),
    );
  }
}

typedef _Quarters = ({Color a, Color b, Color c, Color d, Color mark});

/// The check stands on white, so it takes the darker of the two.
Color _mark(ColorScheme scheme) => scheme.brightness == Brightness.dark
    ? scheme.inversePrimary
    : scheme.primary;

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.quarters,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Null shows a plus on a plain tile.
  final _Quarters? quarters;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    // A tile gives under the finger, as the icon tiles do.
    child: PhonePressGive(
      child: TvTapTarget(
        onTap: onTap,
        child: SizedBox.square(
          dimension: _tile,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: switch (quarters) {
                  null => ColoredBox(
                    color: restingControlFill(context),
                    child: AppIcon(
                      Icons.add,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  final four => Column(
                    children: [_half(four.a, four.b), _half(four.c, four.d)],
                  ),
                },
              ),
              if (quarters case final four? when selected)
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: AppIcon(Icons.check, size: 16, color: four.mark),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _half(Color start, Color end) => Expanded(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: ColoredBox(color: start)),
        Expanded(child: ColoredBox(color: end)),
      ],
    ),
  );
}

/// How the scheme grows out of the accent, shown with that accent.
class _Palettes extends StatelessWidget {
  const _Palettes({required this.theme, required this.onSelected});

  final ThemeSettings theme;
  final ValueChanged<AccentPalette> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final gray = AppTheme.isGraySeed(theme.seedColor);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.appearancePalette, style: text.bodyLarge),
        const SizedBox(height: 2),
        Text(
          gray
              ? l10n.appearancePaletteGray
              : switch (theme.accentPalette) {
                  AccentPalette.calm => l10n.appearancePaletteCalmAbout,
                  AccentPalette.vibrant => l10n.appearancePaletteVibrantAbout,
                  AccentPalette.expressive =>
                    l10n.appearancePaletteExpressiveAbout,
                  AccentPalette.faithful => l10n.appearancePaletteFaithfulAbout,
                },
          style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            // Edge to edge on a phone; closer together on a wide page.
            final count = AccentPalette.values.length;
            final gap = ((constraints.maxWidth - count * _tile) / (count - 1))
                .clamp(_gap, 32.0);
            return AnimatedOpacity(
              opacity: gray ? .38 : 1,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(
                ignoring: gray,
                child: ExcludeFocus(
                  excluding: gray,
                  // A small phone has no room for all four.
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: gap,
                      children: [
                        for (final palette in AccentPalette.values)
                          SizedBox(
                            width: _tile,
                            child: _choice(context, palette, text, colors, gap),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _choice(
    BuildContext context,
    AccentPalette palette,
    TextTheme text,
    ColorScheme colors,
    double gap,
  ) {
    final l10n = context.l10n;
    final name = switch (palette) {
      AccentPalette.calm => l10n.appearancePaletteCalm,
      AccentPalette.vibrant => l10n.appearancePaletteVibrant,
      AccentPalette.expressive => l10n.appearancePaletteExpressive,
      AccentPalette.faithful => l10n.appearancePaletteFaithful,
    };
    final selected = palette == theme.accentPalette;
    final scheme = _schemeOf(context, theme.seedColor, palette);
    return Column(
      children: [
        _Tile(
          key: ValueKey(palette),
          label: name,
          selected: selected,
          onTap: () => onSelected(palette),
          quarters: (
            a: scheme.primary,
            b: scheme.tertiary,
            c: scheme.primaryContainer,
            d: scheme.tertiaryContainer,
            mark: _mark(scheme),
          ),
        ),
        const SizedBox(height: 8),
        // A long name may use half of the gap on each side of its tile.
        OverflowBox(
          maxWidth: _tile + gap - 4,
          fit: OverflowBoxFit.deferToChild,
          child: ExcludeSemantics(
            child: Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.labelMedium?.copyWith(
                color: selected ? colors.onSurface : colors.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w700 : null,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Picks the person's own accent: a hue to drag, a code to write or paste,
/// and with the palette that keeps them, its strength and lightness.
class _OwnColor extends ConsumerStatefulWidget {
  const _OwnColor({super.key, required this.onCode});

  /// A code with a hue was written or pasted.
  final VoidCallback onCode;

  @override
  ConsumerState<_OwnColor> createState() => _OwnColorState();
}

class _OwnColorState extends ConsumerState<_OwnColor> {
  /// The app takes a new theme this often while a finger drags.
  static const _pace = Duration(milliseconds: 90);

  /// Less than this could round to a gray, which has no strength to set.
  static const double _faintest = 8;
  static const double _darkest = 20;
  static const double _lightest = 90;

  final _code = TextEditingController();
  late double _hue;
  late double _chroma;
  late double _tone;
  late Color _color;
  bool _wrong = false;
  Timer? _next;

  @override
  void initState() {
    super.initState();
    _take(ref.read(themeProvider).seedColor);
    _code.text = colorCode(_color);
  }

  @override
  void dispose() {
    _next?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _take(Color color) {
    final hct = Hct.fromInt(color.toARGB32());
    // Black and white have no hue to start from.
    _hue = AppTheme.isGraySeed(color) ? 0 : hct.hue;
    _chroma = hct.chroma;
    _tone = hct.tone;
    _color = color;
    _wrong = false;
  }

  ThemeNotifier get _themes => ref.read(themeProvider.notifier);

  void _drag({double? hue, double? chroma, double? tone}) {
    setState(() {
      if (AppTheme.isGraySeed(_color)) {
        _chroma = 48;
        _tone = _tone.clamp(40, 80);
      }
      _hue = hue ?? _hue;
      _chroma = chroma ?? _chroma;
      _tone = tone ?? _tone;
      _color = Color(Hct.from(_hue, _chroma, _tone).toInt());
      _code.text = colorCode(_color);
      _wrong = false;
    });
    _next ??= Timer(_pace, () {
      _next = null;
      unawaited(_themes.setCustomSeedColor(_color, save: false));
    });
  }

  void _dropped() {
    _next?.cancel();
    _next = null;
    unawaited(_themes.setCustomSeedColor(_color));
  }

  void _written(String text, {required bool finished}) {
    // Half a code can be a short one; only six digits count while typing.
    final whole = text.replaceAll('#', '').trim().length == 6;
    final color = finished || whole ? parseColorCode(text) : null;
    if (color == null) {
      if (_wrong != finished) setState(() => _wrong = finished);
      return;
    }
    // The field also reports the codes a drag puts into it.
    if (!finished && color == _color) {
      if (_wrong) setState(() => _wrong = false);
      return;
    }
    setState(() => _take(color));
    if (finished) _code.text = colorCode(color);
    if (!AppTheme.isGraySeed(color)) widget.onCode();
    unawaited(_themes.setCustomSeedColor(color));
  }

  // A new code replaces the old one. The tap places its caret first.
  void _focused(bool focused) {
    if (!focused) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _code.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _code.text.length,
      );
    });
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    // A long text is no color; the field shows only its start.
    _code.text = text.substring(0, min(text.length, 32));
    _written(text, finished: true);
  }

  static final _hues = [
    for (var hue = 0; hue <= 360; hue += 15)
      Color(Hct.from(hue % 360, 72, 62).toInt()),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = ref.watch(themeProvider.select((t) => t.accentPalette));
    // Another tile or synced settings can bring a new color while this shows.
    ref.listen(themeProvider.select((t) => t.seedColor), (_, seed) {
      if (_next != null || seed == _color) return;
      setState(() => _take(seed));
      _code.text = colorCode(seed);
    });
    final sliders = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ColorTrackSlider(
          value: _hue / 360,
          colors: _hues,
          semanticLabel: l10n.appearanceColorHue,
          onChanged: (value) => _drag(hue: (value * 360).clamp(0, 359.9)),
          onChangeEnd: _dropped,
        ),
        // The other palettes use nothing but the hue.
        if (palette == AccentPalette.faithful &&
            !AppTheme.isGraySeed(_color)) ...[
          _strength(l10n.appearanceColorStrength),
          _lightness(l10n.appearanceColorLightness),
        ],
      ],
    );
    final field = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: _focused,
            child: AppTextField(
              controller: _code,
              label: l10n.appearanceColorCode,
              hint: '#1DB954',
              errorText: _wrong ? l10n.appearanceColorCodeError : null,
              leading: Center(
                widthFactor: 1,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: _color,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              textInputAction: TextInputAction.done,
              onChanged: (text) => _written(text, finished: false),
              onSubmitted: (text) => _written(text, finished: true),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox.square(
          dimension: 56,
          child: IconButton.filledTonal(
            tooltip: l10n.actionPaste,
            onPressed: _paste,
            icon: const AppIcon(Icons.content_paste),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 520
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [sliders, const SizedBox(height: 12), field],
            )
          : Row(
              children: [
                Expanded(child: sliders),
                const SizedBox(width: 24),
                SizedBox(width: 260, child: field),
              ],
            ),
    );
  }

  Widget _strength(String label) {
    final strongest = max(Hct.from(_hue, 200, _tone).chroma, _faintest + 1);
    Color at(double chroma) => Color(Hct.from(_hue, chroma, _tone).toInt());
    return ColorTrackSlider(
      value: ((_chroma - _faintest) / (strongest - _faintest)).clamp(0.0, 1.0),
      colors: [at(_faintest), at((_faintest + strongest) / 2), at(strongest)],
      semanticLabel: label,
      onChanged: (value) =>
          _drag(chroma: _faintest + value * (strongest - _faintest)),
      onChangeEnd: _dropped,
    );
  }

  Widget _lightness(String label) {
    const range = _lightest - _darkest;
    return ColorTrackSlider(
      value: ((_tone - _darkest) / range).clamp(0.0, 1.0),
      colors: [
        for (var tone = _darkest; tone <= _lightest; tone += 10)
          Color(Hct.from(_hue, _chroma, tone).toInt()),
      ],
      semanticLabel: label,
      onChanged: (value) => _drag(tone: _darkest + value * range),
      onChangeEnd: _dropped,
    );
  }
}
