import 'dart:math' as math;
import 'dart:ui' show Brightness, Color;

import 'package:material_ui/material_ui.dart' show ColorScheme;
import 'package:mornye/models/player_look.dart';

double _cube(double value) => value * value * value;
double _root(double value) => value <= 0 ? 0 : math.pow(value, 1 / 3) as double;
double _linear(double value) => value <= .04045
    ? value / 12.92
    : math.pow((value + .055) / 1.055, 2.4) as double;
double _gamma(double value) => value <= .0031308
    ? math.max(0, value) * 12.92
    : 1.055 * math.pow(value, 1 / 2.4) - .055;

/// A color by its lightness, chroma and hue (radians) in Oklab, where equal
/// steps look equal.
Color oklch(double lightness, double chroma, double hue, [double alpha = 1]) {
  final a = chroma * math.cos(hue);
  final b = chroma * math.sin(hue);
  final l = _cube(lightness + .3963377774 * a + .2158037573 * b);
  final m = _cube(lightness - .1055613458 * a - .0638541728 * b);
  final s = _cube(lightness - .0894841775 * a - 1.2914855480 * b);
  double channel(double value) => _gamma(value).clamp(0.0, 1.0);
  return Color.from(
    alpha: alpha,
    red: channel(4.0767416621 * l - 3.3077115913 * m + .2309699292 * s),
    green: channel(-1.2684380046 * l + 2.6097574011 * m - .3413193965 * s),
    blue: channel(-.0041960863 * l - .7034186147 * m + 1.7076147010 * s),
  );
}

/// The Oklab parts of [color]: lightness, then a and b.
(double, double, double) oklabOf(Color color) {
  final r = _linear(color.r);
  final g = _linear(color.g);
  final b = _linear(color.b);
  final l = _root(.4122214708 * r + .5363325363 * g + .0514459929 * b);
  final m = _root(.2119034982 * r + .6806995451 * g + .1073969566 * b);
  final s = _root(.0883024619 * r + .2817188376 * g + .6299787005 * b);
  return (
    .2104542553 * l + .7936177850 * m - .0040720468 * s,
    1.9779984951 * l - 2.4285922050 * m + .4505937099 * s,
    .0259040371 * l + .7827717662 * m - .8086757660 * s,
  );
}

/// A gray as light as Oklab's [lightness], from 0 to 1. A page's color laid
/// over a picture moves this evenly.
double lookGrayOf(double lightness) => _gamma(_cube(lightness)).clamp(0.0, 1.0);

/// The hue of a cover and how colorful it is, for what a disc or a cassette
/// is made of.
class LookDye {
  const LookDye(this.hue, this.strength);

  factory LookDye.of(Color color) {
    final (_, a, b) = oklabOf(color);
    return LookDye(
      math.atan2(b, a),
      (math.sqrt(a * a + b * b) / .11).clamp(.08, 1.0),
    );
  }

  final double hue;

  /// From 0, gray, to 1.
  final double strength;

  Color call(double lightness, double chroma, [double alpha = 1]) =>
      oklch(lightness, chroma * strength, hue, alpha);

  @override
  bool operator ==(Object other) =>
      other is LookDye && other.hue == hue && other.strength == strength;

  @override
  int get hashCode => Object.hash(hue, strength);
}

typedef _Tones = Map<_Role, (double, double, double, double)>;

enum _Role {
  page,
  low,
  container,
  high,
  highest,
  quiet,
  onQuiet,
  loud,
  onLoud,
  primary,
  onPrimary,
  text,
  text2,
  line,
}

/// Lightness and chroma in the dark, then in the light.
const _Tones _strong = {
  _Role.page: (.31, .072, .875, .07),
  _Role.low: (.355, .078, .91, .055),
  _Role.container: (.385, .082, .84, .078),
  _Role.high: (.415, .085, .82, .08),
  _Role.highest: (.45, .088, .8, .084),
  _Role.quiet: (.475, .09, .785, .09),
  _Role.onQuiet: (.96, .025, .27, .07),
  _Role.loud: (.49, .1, .78, .1),
  _Role.onLoud: (.96, .03, .26, .08),
  _Role.primary: (.9, .085, .4, .115),
  _Role.onPrimary: (.29, .08, .985, .015),
  _Role.text: (.965, .014, .23, .045),
  _Role.text2: (.87, .042, .37, .06),
  _Role.line: (.5, .07, .74, .08),
};

const _Tones _neutral = {
  _Role.page: (0, 0, 1, 0),
  _Role.low: (.175, .003, .965, .002),
  _Role.container: (.2, .004, .945, .002),
  _Role.high: (.235, .004, .925, .002),
  _Role.highest: (.28, .005, .9, .003),
  _Role.quiet: (.32, .005, .895, .003),
  _Role.onQuiet: (.96, .002, .2, .003),
  _Role.loud: (.3, .005, .9, .003),
  _Role.onLoud: (.98, 0, .18, 0),
  _Role.primary: (.97, 0, .19, 0),
  _Role.onPrimary: (.17, 0, 1, 0),
  _Role.text: (.98, 0, .17, 0),
  _Role.text2: (.75, .004, .43, .004),
  _Role.line: (.36, .004, .85, .003),
};

ColorScheme _toned(ColorScheme base, _Tones tones, LookDye dye) {
  final dark = base.brightness == Brightness.dark;
  Color role(_Role role) {
    final (darkL, darkC, lightL, lightC) = tones[role]!;
    return dark ? dye(darkL, darkC) : dye(lightL, lightC);
  }

  return base.copyWith(
    surface: role(_Role.page),
    surfaceContainerLowest: role(_Role.page),
    surfaceContainerLow: role(_Role.low),
    surfaceContainer: role(_Role.container),
    surfaceContainerHigh: role(_Role.high),
    surfaceContainerHighest: role(_Role.highest),
    secondaryContainer: role(_Role.quiet),
    onSecondaryContainer: role(_Role.onQuiet),
    primaryContainer: role(_Role.loud),
    onPrimaryContainer: role(_Role.onLoud),
    primary: role(_Role.primary),
    onPrimary: role(_Role.onPrimary),
    onSurface: role(_Role.text),
    onSurfaceVariant: role(_Role.text2),
    outlineVariant: role(_Role.line),
  );
}

/// The scheme [look] is drawn in. [cover] is the one of the song's cover,
/// [app] the app's own, [picture] the color of the look's own picture. Where
/// that picture fills the page it says whether the page is [dark], in every
/// mode. With [behind] it lies under the text, which is stronger then.
ColorScheme lookScheme(
  LookColor color, {
  required ColorScheme cover,
  required ColorScheme app,
  Color? picture,
  bool? dark,
  bool behind = false,
}) {
  final brightness = switch (dark) {
    true => Brightness.dark,
    false => Brightness.light,
    null => cover.brightness,
  };
  ColorScheme on(ColorScheme scheme) =>
      dark != null && scheme.brightness != brightness
      ? ColorScheme.fromSeed(seedColor: scheme.primary, brightness: brightness)
      : scheme;
  final scheme = switch (color) {
    LookColor.cover => on(cover),
    LookColor.app => on(app),
    LookColor.strong => _toned(on(cover), _strong, LookDye.of(cover.primary)),
    LookColor.neutral => _toned(on(cover), _neutral, const LookDye(0, 0)),
    LookColor.picture =>
      picture == null
          ? on(cover)
          : ColorScheme.fromSeed(seedColor: picture, brightness: brightness),
  };
  if (!behind) return scheme;
  return scheme.copyWith(
    onSurfaceVariant: Color.lerp(scheme.onSurfaceVariant, scheme.onSurface, .6),
  );
}
