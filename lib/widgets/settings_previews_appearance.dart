import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/settings_previews.dart';

/// The colours a small phone screen is drawn in, from one [ColorScheme].
@immutable
class _Ink {
  _Ink.of(ColorScheme scheme, {Color? page})
    : page = page ?? scheme.surface,
      accent = scheme.primary,
      soft = scheme.primaryContainer,
      fill = scheme.surfaceContainerHighest,
      text = scheme.onSurface,
      quiet = scheme.onSurfaceVariant;

  final Color page;
  final Color accent;
  final Color soft;
  final Color fill;
  final Color text;
  final Color quiet;

  @override
  bool operator ==(Object other) =>
      other is _Ink &&
      other.page == page &&
      other.accent == accent &&
      other.soft == soft &&
      other.fill == fill &&
      other.text == text &&
      other.quiet == quiet;

  @override
  int get hashCode => Object.hash(page, accent, soft, fill, text, quiet);
}

/// The outline of a small phone: [frame] at rest, [chosen] when in use.
@immutable
class _Outline {
  _Outline.of(ColorScheme scheme)
    : frame = scheme.outlineVariant,
      chosen = scheme.primary;

  final Color frame;
  final Color chosen;

  @override
  bool operator ==(Object other) =>
      other is _Outline && other.frame == frame && other.chosen == chosen;

  @override
  int get hashCode => Object.hash(frame, chosen);
}

List<double> _lerpList(List<double> a, List<double> b, double t) => [
  for (var i = 0; i < b.length; i++)
    lerpDouble(i < a.length ? a[i] : b[i], b[i], t)!,
];

Paint _fill(Color color, [double alpha = 1]) =>
    Paint()..color = color.withValues(alpha: color.a * alpha.clamp(0, 1));

void _line(
  Canvas canvas,
  Offset from,
  double length,
  Color color, {
  double width = 3,
}) {
  if (length <= 0 || width <= 0) return;
  canvas.drawLine(
    from,
    from.translate(length, 0),
    Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width,
  );
}

void _square(Canvas canvas, Rect rect, Paint paint, [double radius = 2.5]) =>
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      paint,
    );

/// A small phone: its [page], [screen] drawn clipped inside [bounds], and
/// an outline that turns to the chosen colour as [use] reaches 1.
void _phone(
  Canvas canvas,
  Rect bounds, {
  required Color page,
  required _Outline outline,
  required double use,
  required void Function(Rect screen) screen,
}) {
  final outer = RRect.fromRectAndRadius(bounds, const Radius.circular(10));
  canvas.drawRRect(outer, Paint()..color = page);
  canvas.save();
  canvas.clipRRect(outer);
  screen(bounds);
  canvas.restore();
  canvas.drawRRect(
    outer.deflate(0.75),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Color.lerp(outline.frame, outline.chosen, use.clamp(0, 1))!,
  );
}

/// A Material bottom bar across the foot of [s], with the pill on [tab].
void _bottomBar(
  Canvas canvas,
  Rect s,
  _Ink ink, {
  double height = 0.14,
  int tab = 0,
  double alpha = 1,
}) {
  final top = s.bottom - s.height * height;
  canvas.drawRect(
    Rect.fromLTRB(s.left, top, s.right, s.bottom),
    _fill(ink.fill, alpha),
  );
  final center = top + (s.bottom - top) / 2;
  for (var index = 0; index < 4; index++) {
    final dot = Offset(s.left + s.width * (0.125 + index * 0.25), center);
    if (index == tab) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: dot,
            width: s.width * 0.2,
            height: (s.bottom - top) * 0.42,
          ),
          Radius.circular(s.height),
        ),
        _fill(ink.soft, alpha),
      );
    }
    canvas.drawCircle(
      dot,
      2.2,
      _fill(index == tab ? ink.accent : ink.quiet, 0.85 * alpha),
    );
  }
}

/// The two app styles as small phones, the one in use outlined: Material
/// with its full width bottom bar, Mornye with a large title over an inset
/// list and a floating tab bar.
class AppStylePreview extends StatelessWidget {
  const AppStylePreview({super.key, required this.mornye});

  final bool mornye;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<double>(
      value: mornye ? 1 : 0,
      lerp: (a, b, t) => lerpDouble(a, b, t)!,
      builder: (context, value) => CustomPaint(
        size: Size.infinite,
        painter: _StylePainter(
          mornye: value,
          ink: _Ink.of(scheme),
          outline: _Outline.of(scheme),
        ),
      ),
    );
  }
}

class _StylePainter extends CustomPainter {
  _StylePainter({
    required this.mornye,
    required this.ink,
    required this.outline,
  });

  /// 0 for Material, 1 for Mornye.
  final double mornye;
  final _Ink ink;
  final _Outline outline;

  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height;
    final width = height * 0.5;
    const gap = 28.0;
    final left = (size.width - width * 2 - gap) / 2;
    _material(canvas, Rect.fromLTWH(left, 0, width, height), 1 - mornye);
    _mornye(
      canvas,
      Rect.fromLTWH(left + width + gap, 0, width, height),
      mornye,
    );
  }

  void _material(Canvas canvas, Rect bounds, double use) {
    final e = 0.35 + 0.65 * use;
    _phone(
      canvas,
      bounds,
      page: ink.page,
      outline: outline,
      use: use,
      screen: (s) {
        final w = s.width, h = s.height;
        double x(double f) => s.left + w * f;
        double y(double f) => s.top + h * f;
        _line(
          canvas,
          Offset(x(0.16), y(0.13)),
          w * 0.44,
          ink.text.withValues(alpha: 0.8 * e),
          width: 4,
        );
        // Shortcuts as pills, then quick play tiles with their covers.
        for (final (from, to) in [(0.12, 0.5), (0.56, 0.94)]) {
          canvas.drawRRect(
            RRect.fromLTRBR(
              x(from),
              y(0.21),
              x(to),
              y(0.27),
              Radius.circular(h),
            ),
            _fill(ink.fill, e),
          );
        }
        for (var row = 0; row < 2; row++) {
          for (var column = 0; column < 2; column++) {
            final tile = Rect.fromLTWH(
              x(0.12 + column * 0.42),
              y(0.34 + row * 0.1),
              w * 0.38,
              h * 0.075,
            );
            _square(canvas, tile, _fill(ink.fill, e));
            _square(
              canvas,
              Rect.fromLTWH(tile.left, tile.top, tile.height, tile.height),
              _fill(ink.accent, 0.85 * e),
            );
          }
        }
        for (var index = 0; index < 3; index++) {
          _square(
            canvas,
            Rect.fromLTWH(x(0.12 + index * 0.265), y(0.58), w * 0.23, w * 0.23),
            _fill(index == 0 ? ink.accent : ink.soft, e),
            3,
          );
        }
        _bottomBar(canvas, s, ink, alpha: e);
      },
    );
  }

  void _mornye(Canvas canvas, Rect bounds, double use) {
    final e = 0.35 + 0.65 * use;
    _phone(
      canvas,
      bounds,
      page: ink.page,
      outline: outline,
      use: use,
      screen: (s) {
        final w = s.width, h = s.height;
        double x(double f) => s.left + w * f;
        double y(double f) => s.top + h * f;
        // A large bold title over an inset list of rows.
        _line(
          canvas,
          Offset(x(0.15), y(0.14)),
          w * 0.5,
          ink.text.withValues(alpha: 0.85 * e),
          width: 5.5,
        );
        final list = Rect.fromLTRB(x(0.1), y(0.24), x(0.9), y(0.64));
        _square(canvas, list, _fill(ink.fill, e), 7);
        final rowHeight = list.height / 3;
        for (var row = 0; row < 3; row++) {
          final top = list.top + row * rowHeight;
          final cover = rowHeight * 0.52;
          final start = list.left + w * 0.06;
          _square(
            canvas,
            Rect.fromLTWH(start, top + (rowHeight - cover) / 2, cover, cover),
            _fill(row == 0 ? ink.accent : ink.soft, e),
            2,
          );
          _line(
            canvas,
            Offset(start + cover + 5, top + rowHeight / 2),
            w * 0.3,
            ink.text.withValues(alpha: 0.7 * e),
            width: 2.5,
          );
          if (row > 0) {
            canvas.drawLine(
              Offset(start + cover + 3, top),
              Offset(list.right, top),
              Paint()
                ..color = ink.quiet.withValues(alpha: 0.3 * e)
                ..strokeWidth = 0.8,
            );
          }
        }
        // The tab bar floats above the bottom edge as one capsule.
        final bar = Rect.fromLTRB(x(0.14), y(0.82), x(0.86), y(0.92));
        _square(canvas, bar, _fill(ink.fill, e), bar.height);
        for (var tab = 0; tab < 3; tab++) {
          canvas.drawCircle(
            Offset(bar.left + bar.width * (0.22 + tab * 0.28), bar.center.dy),
            2.2,
            _fill(tab == 0 ? ink.accent : ink.quiet, 0.85 * e),
          );
        }
      },
    );
  }

  @override
  bool shouldRepaint(_StylePainter old) =>
      old.mornye != mornye || old.ink != ink || old.outline != outline;
}

/// A plain app screen in [ink]: the status line, a title, three rows with
/// covers and the bottom bar.
void _themeScreen(Canvas canvas, Rect s, _Ink ink) {
  final w = s.width, h = s.height;
  double x(double f) => s.left + w * f;
  double y(double f) => s.top + h * f;
  _line(canvas, Offset(x(0.14), y(0.06)), w * 0.14, ink.quiet, width: 2);
  _square(
    canvas,
    Rect.fromLTRB(x(0.72), y(0.045), x(0.86), y(0.075)),
    _fill(ink.quiet),
    1,
  );
  _line(canvas, Offset(x(0.14), y(0.16)), w * 0.46, ink.text, width: 4);
  for (var row = 0; row < 3; row++) {
    final top = y(0.25 + row * 0.15);
    final cover = w * 0.22;
    _square(
      canvas,
      Rect.fromLTWH(x(0.12), top, cover, cover),
      _fill(row == 0 ? ink.accent : ink.soft),
    );
    _line(
      canvas,
      Offset(x(0.12) + cover + 5, top + cover * 0.3),
      w * 0.36,
      ink.text.withValues(alpha: 0.8),
      width: 2.5,
    );
    _line(
      canvas,
      Offset(x(0.12) + cover + 5, top + cover * 0.75),
      w * 0.22,
      ink.quiet,
      width: 2,
    );
  }
  _bottomBar(canvas, s, ink);
}

/// What a [ThemeModePreview] animates: how much each of the system, light
/// and dark phones is the one in use, and how black the dark page is.
@immutable
class _ModeValues {
  const _ModeValues(this.use, this.black);

  final List<double> use;
  final double black;

  static _ModeValues lerp(_ModeValues a, _ModeValues b, double t) =>
      _ModeValues(_lerpList(a.use, b.use, t), lerpDouble(a.black, b.black, t)!);
}

/// Three small screens: one that follows the phone (light over dark), one
/// light and one dark, the chosen one outlined. With [black] the dark pages
/// turn pure black.
class ThemeModePreview extends StatelessWidget {
  const ThemeModePreview({super.key, required this.mode, required this.black});

  final ThemeMode mode;
  final bool black;

  /// The scheme of [brightness] from the same accent, on the neutral
  /// surfaces the app's phone themes use.
  static ColorScheme _other(ColorScheme scheme, Brightness brightness) =>
      AppTheme.neutralSurfaces(
        ColorScheme.fromSeed(seedColor: scheme.primary, brightness: brightness),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final light = dark ? _other(scheme, Brightness.light) : scheme;
    final night = dark ? scheme : _other(scheme, Brightness.dark);
    return SettingsPreviewMotion<_ModeValues>(
      value: _ModeValues([
        for (final each in [ThemeMode.system, ThemeMode.light, ThemeMode.dark])
          each == mode ? 1 : 0,
      ], black ? 1 : 0),
      lerp: _ModeValues.lerp,
      builder: (context, values) => CustomPaint(
        size: Size.infinite,
        painter: _ThemeModePainter(
          values: values,
          light: _Ink.of(light),
          dark: _Ink.of(night),
          // The scheme's own tone 0, the black an AMOLED page uses.
          black: night.shadow,
          outline: _Outline.of(scheme),
        ),
      ),
    );
  }
}

class _ThemeModePainter extends CustomPainter {
  _ThemeModePainter({
    required this.values,
    required this.light,
    required this.dark,
    required this.black,
    required this.outline,
  });

  final _ModeValues values;
  final _Ink light;
  final _Ink dark;
  final Color black;
  final _Outline outline;

  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height;
    final width = height * 0.5;
    const gap = 22.0;
    final left = (size.width - width * 3 - gap * 2) / 2;
    final night = Color.lerp(dark.page, black, values.black)!;
    for (var index = 0; index < 3; index++) {
      final use = values.use[index];
      final bounds = Rect.fromLTWH(
        left + index * (width + gap),
        0,
        width,
        height,
      );
      // The phones not in use step back a little.
      final scale = 0.9 + 0.1 * use.clamp(0, 1);
      canvas.save();
      canvas.translate(bounds.center.dx, bounds.bottom);
      canvas.scale(scale);
      canvas.translate(-bounds.center.dx, -bounds.bottom);
      _phone(
        canvas,
        bounds,
        page: index == 1 ? light.page : night,
        outline: outline,
        use: use,
        screen: (s) {
          if (index == 1) {
            _themeScreen(canvas, s, light);
            return;
          }
          if (index == 0) {
            // Follows the phone: light above the diagonal, dark below it.
            canvas.drawRect(s, Paint()..color = light.page);
            _themeScreen(canvas, s, light);
            canvas.clipPath(
              Path()
                ..moveTo(s.right, s.top)
                ..lineTo(s.right, s.bottom)
                ..lineTo(s.left, s.bottom)
                ..close(),
            );
            canvas.drawRect(s, Paint()..color = night);
          }
          _themeScreen(canvas, s, dark);
        },
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ThemeModePainter old) =>
      !listEquals(old.values.use, values.use) ||
      old.values.black != values.black ||
      old.light != light ||
      old.dark != dark ||
      old.black != black ||
      old.outline != outline;
}

/// What a [LayoutPreview] animates.
@immutable
class _LayoutValues {
  const _LayoutValues({
    required this.size,
    required this.statusBar,
    required this.grid,
  });

  /// The interface size being chosen.
  final double size;

  /// 1 while the status bar shows, 0 once it is hidden.
  final double statusBar;

  /// 1 for the grid, 0 for the list.
  final double grid;

  static _LayoutValues lerp(_LayoutValues a, _LayoutValues b, double t) =>
      _LayoutValues(
        size: lerpDouble(a.size, b.size, t)!,
        statusBar: lerpDouble(a.statusBar, b.statusBar, t)!,
        grid: lerpDouble(a.grid, b.grid, t)!,
      );
}

/// The Library as two small phones, a list and a grid, the chosen view
/// outlined. Rows and type grow with [size], the interface size being
/// chosen, and the status bar slides away while [statusBar] is off.
/// [applied] is the size the app is drawn at now: the phones keep their
/// size on screen while everything around them scales.
class LayoutPreview extends StatelessWidget {
  const LayoutPreview({
    super.key,
    required this.size,
    required this.applied,
    required this.statusBar,
    required this.grid,
  });

  final double size;
  final double applied;
  final bool statusBar;
  final bool grid;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<_LayoutValues>(
      value: _LayoutValues(
        size: size,
        statusBar: statusBar ? 1 : 0,
        grid: grid ? 1 : 0,
      ),
      lerp: _LayoutValues.lerp,
      builder: (context, values) => CustomPaint(
        size: Size.infinite,
        painter: _LayoutPainter(
          values: values,
          applied: applied,
          ink: _Ink.of(scheme),
          outline: _Outline.of(scheme),
        ),
      ),
    );
  }
}

class _LayoutPainter extends CustomPainter {
  _LayoutPainter({
    required this.values,
    required this.applied,
    required this.ink,
    required this.outline,
  });

  final _LayoutValues values;
  final double applied;
  final _Ink ink;
  final _Outline outline;

  @override
  void paint(Canvas canvas, Size size) {
    // Full height at the smallest size, so a larger app keeps the phones
    // the same size on screen.
    final height =
        size.height *
        minInterfaceScale /
        applied.clamp(minInterfaceScale, maxInterfaceScale);
    final width = height * 0.5;
    const gap = 28.0;
    final left = (size.width - width * 2 - gap) / 2;
    final top = (size.height - height) / 2;
    for (final grid in [false, true]) {
      final use = grid ? values.grid : 1 - values.grid;
      _phone(
        canvas,
        Rect.fromLTWH(left + (grid ? width + gap : 0), top, width, height),
        page: ink.page,
        outline: outline,
        use: use,
        screen: (s) => _library(canvas, s, grid: grid, e: 0.35 + 0.65 * use),
      );
    }
  }

  void _library(
    Canvas canvas,
    Rect s, {
    required bool grid,
    required double e,
  }) {
    // A design unit of a 100 tall phone, at the chosen interface size.
    final u = s.height / 100 * values.size;
    final w = s.width;
    // The status bar belongs to the system: it keeps its size.
    final status = s.height * 0.08 * values.statusBar;
    if (values.statusBar > 0) {
      final mid = s.top + status / 2;
      _line(
        canvas,
        Offset(s.left + w * 0.14, mid),
        w * 0.14,
        ink.quiet.withValues(alpha: values.statusBar * e),
        width: 2,
      );
      _square(
        canvas,
        Rect.fromLTRB(
          s.left + w * 0.72,
          mid - 1.5,
          s.left + w * 0.86,
          mid + 1.5,
        ),
        _fill(ink.quiet, values.statusBar * e),
        1,
      );
    }
    final edge = s.left + 6 * u;
    var y = s.top + status + 5 * u;
    _line(
      canvas,
      Offset(edge, y + 2 * u),
      (w - 12 * u) * 0.55,
      ink.text.withValues(alpha: 0.85 * e),
      width: 3.5 * u,
    );
    y += 9 * u;
    final bar = 11 * u;
    if (grid) {
      final columns = ((w / u - 12) / 20).floor().clamp(2, 4);
      final cell = (w - 12 * u - (columns - 1) * 4 * u) / columns;
      for (var row = 0; y < s.bottom - bar; row++) {
        for (var column = 0; column < columns; column++) {
          final x = edge + column * (cell + 4 * u);
          _square(
            canvas,
            Rect.fromLTWH(x, y, cell, cell),
            _fill((row + column).isEven ? ink.accent : ink.soft, e),
            2 * u,
          );
          _line(
            canvas,
            Offset(x + 0.5 * u, y + cell + 3 * u),
            cell * 0.6,
            ink.text.withValues(alpha: 0.7 * e),
            width: 1.8 * u,
          );
        }
        y += cell + 8 * u;
      }
    } else {
      for (var row = 0; y < s.bottom - bar; row++) {
        final cover = 9 * u;
        _square(
          canvas,
          Rect.fromLTWH(edge, y, cover, cover),
          _fill(row.isEven ? ink.accent : ink.soft, e),
          1.5 * u,
        );
        final start = edge + cover + 4 * u;
        final room = s.right - 6 * u - start;
        _line(
          canvas,
          Offset(start, y + cover * 0.3),
          room * 0.8,
          ink.text.withValues(alpha: 0.75 * e),
          width: 2.2 * u,
        );
        _line(
          canvas,
          Offset(start, y + cover * 0.78),
          room * 0.45,
          ink.quiet.withValues(alpha: 0.8 * e),
          width: 1.8 * u,
        );
        y += cover + 4 * u;
      }
    }
    _bottomBar(canvas, s, ink, height: bar / s.height, tab: 1, alpha: e);
  }

  @override
  bool shouldRepaint(_LayoutPainter old) =>
      old.values.size != values.size ||
      old.values.statusBar != values.statusBar ||
      old.values.grid != values.grid ||
      old.applied != applied ||
      old.ink != ink ||
      old.outline != outline;
}

/// What a [HomePreview] animates: each section's place down Home and how
/// much of it shows, in [HomeSection.values] order, and Home's length.
@immutable
class _HomeValues {
  const _HomeValues(this.top, this.shown, this.length);

  final List<double> top;
  final List<double> shown;
  final double length;

  static _HomeValues lerp(_HomeValues a, _HomeValues b, double t) =>
      _HomeValues(
        _lerpList(a.top, b.top, t),
        _lerpList(a.shown, b.shown, t),
        lerpDouble(a.length, b.length, t)!,
      );
}

/// Home in small, over two phones: its top, then further down. The
/// sections of [order] that [shows] stack as Home stacks them.
class HomePreview extends StatelessWidget {
  const HomePreview({super.key, required this.order, required this.shows});

  /// The sections this style and setup have, in the person's order.
  final List<HomeSection> order;
  final bool Function(HomeSection section) shows;

  static double _height(HomeSection section) => switch (section) {
    HomeSection.shortcuts => 7,
    HomeSection.continueListening || HomeSection.link => 13,
    HomeSection.quickPlay => 27,
    HomeSection.mixes || HomeSection.topPicks => 25,
    HomeSection.unfinished ||
    HomeSection.downloads ||
    HomeSection.stations => 18,
    _ => 20,
  };

  static const _gap = 7.0;

  _HomeValues _values() {
    final count = HomeSection.values.length;
    final top = List<double>.filled(count, 0);
    final shown = List<double>.filled(count, 0);
    var y = 0.0;
    for (final section in order) {
      // A hidden section waits at its place, so it fades in there.
      top[section.index] = y;
      if (!shows(section)) continue;
      shown[section.index] = 1;
      y += _height(section) + _gap;
    }
    return _HomeValues(top, shown, y);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<_HomeValues>(
      value: _values(),
      lerp: _HomeValues.lerp,
      builder: (context, values) => CustomPaint(
        size: Size.infinite,
        painter: _HomePainter(
          values: values,
          ink: _Ink.of(scheme),
          outline: _Outline.of(scheme),
        ),
      ),
    );
  }
}

class _HomePainter extends CustomPainter {
  _HomePainter({
    required this.values,
    required this.ink,
    required this.outline,
  });

  final _HomeValues values;
  final _Ink ink;
  final _Outline outline;

  static const _header = 24.0;
  static const _bar = 0.12;

  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height;
    final width = height * 0.5;
    const gap = 28.0;
    final left = (size.width - width * 2 - gap) / 2;
    final barHeight = height * _bar;
    // The first phone shows Home under its greeting, the second carries on
    // from where the first one's bar begins.
    final first = height - barHeight - _header;
    final capacity = first + height - barHeight - 6;
    final scale = values.length <= 0
        ? 1.0
        : (capacity / values.length).clamp(0.4, 1.0);
    for (final (index, offset) in [(0, _header), (1, 6 - first)]) {
      _phone(
        canvas,
        Rect.fromLTWH(left + index * (width + gap), 0, width, height),
        page: ink.page,
        outline: outline,
        // Both phones are the same Home: nothing here is chosen.
        use: 0,
        screen: (s) {
          if (index == 0) {
            _line(
              canvas,
              Offset(s.left + 6, s.top + 10),
              s.width * 0.6,
              ink.text,
              width: 4.5,
            );
            _line(
              canvas,
              Offset(s.left + 6, s.top + 17),
              s.width * 0.38,
              ink.quiet,
              width: 2,
            );
          }
          canvas.save();
          canvas.clipRect(
            Rect.fromLTRB(
              s.left,
              s.top + (index == 0 ? _header - 2 : 0),
              s.right,
              s.bottom - barHeight,
            ),
          );
          for (final section in HomeSection.values) {
            final shown = values.shown[section.index];
            if (shown <= 0.01) continue;
            final rect = Rect.fromLTWH(
              s.left + 5,
              s.top + offset + values.top[section.index] * scale,
              s.width - 10,
              HomePreview._height(section) * scale,
            );
            if (rect.bottom < s.top || rect.top > s.bottom) continue;
            canvas.save();
            // A section leaving folds up as it fades.
            canvas.clipRect(
              Rect.fromLTWH(
                s.left,
                rect.top,
                s.width,
                (rect.height + HomePreview._gap * scale) * shown,
              ),
            );
            _section(canvas, section, rect, scale, shown);
            canvas.restore();
          }
          canvas.restore();
          _bottomBar(canvas, s, ink, height: _bar);
        },
      );
    }
  }

  void _section(
    Canvas canvas,
    HomeSection section,
    Rect r,
    double f,
    double alpha,
  ) {
    Paint fill(Color color) => _fill(color, alpha);
    void title() => _line(
      canvas,
      Offset(r.left + 1, r.top + 1.5 * f),
      r.width * 0.45,
      ink.text.withValues(alpha: 0.85 * alpha),
      width: 2.5 * f,
    );
    final body = Rect.fromLTRB(r.left, r.top + 5 * f, r.right, r.bottom);
    switch (section) {
      case HomeSection.shortcuts:
        var x = r.left;
        for (final share in [0.42, 0.36, 0.42]) {
          final width = r.width * share;
          _square(
            canvas,
            Rect.fromLTWH(x, r.top, width, r.height),
            fill(ink.fill),
            r.height,
          );
          x += width + 3;
        }
      case HomeSection.continueListening || HomeSection.link:
        _square(canvas, r, fill(ink.fill), 3 * f);
        final cover = r.height - 4 * f;
        final round = section == HomeSection.link;
        _square(
          canvas,
          Rect.fromLTWH(r.left + 2 * f, r.top + 2 * f, cover, cover),
          fill(ink.accent),
          round ? cover : 2 * f,
        );
        _line(
          canvas,
          Offset(r.left + cover + 6 * f, r.center.dy - 1.5 * f),
          r.width * 0.4,
          ink.text.withValues(alpha: 0.8 * alpha),
          width: 2 * f,
        );
        _line(
          canvas,
          Offset(r.left + cover + 6 * f, r.center.dy + 2.5 * f),
          r.width * 0.25,
          ink.quiet.withValues(alpha: 0.8 * alpha),
          width: 1.6 * f,
        );
      case HomeSection.quickPlay:
        title();
        final tile = (body.height - 4 * f) / 3;
        final width = (body.width - 3) / 2;
        for (var row = 0; row < 3; row++) {
          for (var column = 0; column < 2; column++) {
            final rect = Rect.fromLTWH(
              body.left + column * (width + 3),
              body.top + row * (tile + 2 * f),
              width,
              tile,
            );
            _square(canvas, rect, fill(ink.fill), 1.5 * f);
            _square(
              canvas,
              Rect.fromLTWH(rect.left, rect.top, tile, tile),
              fill((row + column).isEven ? ink.accent : ink.soft),
              1.5 * f,
            );
          }
        }
      case HomeSection.unfinished || HomeSection.downloads:
        title();
        final row = (body.height - 2 * f) / 2;
        for (var index = 0; index < 2; index++) {
          final top = body.top + index * (row + 2 * f);
          _square(
            canvas,
            Rect.fromLTWH(body.left, top, row, row),
            fill(index == 0 ? ink.accent : ink.soft),
            1.5 * f,
          );
          _line(
            canvas,
            Offset(body.left + row + 4 * f, top + row / 2),
            body.width * (section == HomeSection.downloads ? 0.5 : 0.4),
            (section == HomeSection.downloads ? ink.accent : ink.text)
                .withValues(alpha: 0.75 * alpha),
            width: 1.8 * f,
          );
        }
      case HomeSection.stations:
        title();
        final side = body.height;
        for (var index = 0; index < 4; index++) {
          canvas.drawCircle(
            Offset(body.left + side / 2 + index * (side + 3), body.center.dy),
            side / 2,
            fill(index == 0 ? ink.accent : ink.soft),
          );
        }
      default:
        title();
        final side = body.height;
        for (var index = 0; index < 4; index++) {
          _square(
            canvas,
            Rect.fromLTWH(body.left + index * (side + 3), body.top, side, side),
            fill(index == 0 ? ink.accent : ink.soft),
            2.5 * f,
          );
        }
    }
  }

  @override
  bool shouldRepaint(_HomePainter old) =>
      !listEquals(old.values.top, values.top) ||
      !listEquals(old.values.shown, values.shown) ||
      old.values.length != values.length ||
      old.ink != ink ||
      old.outline != outline;
}

/// The bar's destinations on a phone, in order.
enum _BarTab { home, library, radio, repo, search }

/// What a [StartupTabPreview] animates: how much each destination is in the
/// bar and how much it is the one the app opens on, in [_BarTab] order.
@immutable
class _BarValues {
  const _BarValues(this.present, this.chosen);

  final List<double> present;
  final List<double> chosen;

  static _BarValues lerp(_BarValues a, _BarValues b, double t) => _BarValues(
    _lerpList(a.present, b.present, t),
    _lerpList(a.chosen, b.chosen, t),
  );
}

/// A small phone screen ending in the bottom bar: Home, Library, Radio
/// while it is a tab, the Repo while [repo] shows it, and Search. The tab
/// the app opens on carries the pill, and its screen sits above the bar.
class StartupTabPreview extends StatelessWidget {
  const StartupTabPreview({
    super.key,
    required this.tab,
    required this.radio,
    required this.repo,
  });

  final StartupTab tab;
  final bool radio;
  final bool repo;

  static (IconData, IconData) _icons(_BarTab tab) => switch (tab) {
    _BarTab.home => (Icons.home_outlined, Icons.home),
    _BarTab.library => (Icons.library_music_outlined, Icons.library_music),
    _BarTab.radio => (Icons.radio_outlined, Icons.radio),
    _BarTab.repo => (Icons.extension_outlined, Icons.extension),
    _BarTab.search => (Icons.search, Icons.search),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final opens = switch (tab) {
      StartupTab.home => _BarTab.home,
      StartupTab.library => _BarTab.library,
      StartupTab.radio => _BarTab.radio,
      StartupTab.search => _BarTab.search,
    };
    return SettingsPreviewMotion<_BarValues>(
      value: _BarValues(
        [
          for (final each in _BarTab.values)
            switch (each) {
              _BarTab.radio => radio ? 1 : 0,
              _BarTab.repo => repo ? 1 : 0,
              _ => 1,
            },
        ],
        [for (final each in _BarTab.values) each == opens ? 1 : 0],
      ),
      lerp: _BarValues.lerp,
      builder: (context, values) => LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.clamp(0.0, 300.0);
          const barHeight = 46.0;
          final total = values.present.fold<double>(
            0,
            (sum, each) => sum + each,
          );
          final centers = <double>[];
          var start = 0.0;
          for (final each in values.present) {
            centers.add((start + each / 2) / total * width);
            start += each;
          }
          var pill = 0.0;
          for (final (index, weight) in values.chosen.indexed) {
            pill += weight * centers[index];
          }
          return Center(
            child: Container(
              width: width,
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: scheme.outlineVariant, width: 1.5),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  Positioned.fill(
                    bottom: barHeight,
                    child: CustomPaint(
                      painter: _TabScreenPainter(
                        chosen: values.chosen,
                        ink: _Ink.of(scheme),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: barHeight,
                    child: ColoredBox(color: scheme.surfaceContainerHighest),
                  ),
                  Positioned(
                    left: pill - 22,
                    bottom: 17,
                    width: 44,
                    height: 24,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  for (final (index, each) in _BarTab.values.indexed)
                    if (values.present[index] > 0.01)
                      Positioned(
                        left: centers[index] - 20,
                        bottom: 0,
                        width: 40,
                        height: barHeight,
                        child: Opacity(
                          opacity: values.present[index].clamp(0.0, 1.0),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AppIcon(
                                values.chosen[index] > 0.5
                                    ? _icons(each).$2
                                    : _icons(each).$1,
                                size: 18,
                                color: values.chosen[index] > 0.5
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 6),
                              Container(
                                width: 14,
                                height: 2,
                                decoration: BoxDecoration(
                                  color: scheme.onSurfaceVariant,
                                  borderRadius: BorderRadius.circular(1),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The screen each destination opens on, faded by how [chosen] it is.
class _TabScreenPainter extends CustomPainter {
  _TabScreenPainter({required this.chosen, required this.ink});

  final List<double> chosen;
  final _Ink ink;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    const edge = 14.0;
    for (final tab in _BarTab.values) {
      final a = chosen[tab.index];
      if (a <= 0.01) continue;
      Paint fill(Color color) => _fill(color, a);
      void title(double y) => _line(
        canvas,
        Offset(edge, y),
        w * 0.3,
        ink.text.withValues(alpha: a),
        width: 5,
      );
      void rows(double from) {
        for (var row = 0; row < 2; row++) {
          final top = from + row * 18;
          _square(
            canvas,
            Rect.fromLTWH(edge, top, 13, 13),
            fill(row == 0 ? ink.accent : ink.soft),
          );
          _line(
            canvas,
            Offset(edge + 20, top + 4),
            w * 0.34,
            ink.text.withValues(alpha: 0.75 * a),
            width: 2.5,
          );
          _line(
            canvas,
            Offset(edge + 20, top + 10),
            w * 0.2,
            ink.quiet.withValues(alpha: a),
            width: 2,
          );
        }
      }

      switch (tab) {
        case _BarTab.home:
          title(h * 0.22);
          var x = edge;
          for (final width in [62.0, 48.0, 62.0]) {
            _square(
              canvas,
              Rect.fromLTWH(x, h * 0.38, width, 10),
              fill(ink.fill),
              5,
            );
            x += width + 6;
          }
          for (var index = 0; index < 8; index++) {
            _square(
              canvas,
              Rect.fromLTWH(edge + index * 36, h * 0.56, 28, 28),
              fill(index == 0 ? ink.accent : ink.soft),
              6,
            );
          }
        case _BarTab.library:
          title(h * 0.22);
          var x = edge;
          for (final width in [30.0, 38.0, 30.0]) {
            _square(
              canvas,
              Rect.fromLTWH(x, h * 0.36, width, 9),
              fill(ink.fill),
              4.5,
            );
            x += width + 5;
          }
          rows(h * 0.54);
        case _BarTab.radio:
          title(h * 0.22);
          for (var index = 0; index < 5; index++) {
            canvas.drawCircle(
              Offset(edge + 15 + index * 38, h * 0.52),
              15,
              fill(index == 0 ? ink.accent : ink.soft),
            );
          }
          _line(
            canvas,
            Offset(edge, h * 0.86),
            w * 0.4,
            ink.text.withValues(alpha: 0.75 * a),
            width: 2.5,
          );
        case _BarTab.search:
          _square(
            canvas,
            Rect.fromLTWH(edge, h * 0.14, w - edge * 2, 18),
            fill(ink.fill),
            9,
          );
          canvas.drawCircle(
            Offset(edge + 12, h * 0.14 + 9),
            3.5,
            fill(ink.quiet),
          );
          final tile = (w - edge * 2 - 8) / 2;
          for (var index = 0; index < 4; index++) {
            _square(
              canvas,
              Rect.fromLTWH(
                edge + (index % 2) * (tile + 8),
                h * 0.42 + (index ~/ 2) * 21,
                tile,
                16,
              ),
              fill(index == 0 ? ink.accent : ink.soft),
              6,
            );
          }
        case _BarTab.repo:
          break;
      }
    }
  }

  @override
  bool shouldRepaint(_TabScreenPainter old) =>
      !listEquals(old.chosen, chosen) || old.ink != ink;
}

/// One cover that makes one trip along a track each time [speed] changes,
/// at that speed, and then rests. Reduced motion places it at once.
class AnimationSpeedPreview extends StatefulWidget {
  const AnimationSpeedPreview({super.key, required this.speed});

  /// The animation speed setting, where 2 is twice as fast.
  final double speed;

  @override
  State<AnimationSpeedPreview> createState() => _AnimationSpeedPreviewState();
}

class _AnimationSpeedPreviewState extends State<AnimationSpeedPreview> {
  bool _atEnd = false;

  @override
  void didUpdateWidget(AnimationSpeedPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.speed != widget.speed) _atEnd = !_atEnd;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final page = AppMotion.materialPage;
    // The designed trip at the chosen speed, whatever pace applies now.
    final trip = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : page.duration * (1 / (MotionPace.timeScale * widget.speed));
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _atEnd ? 1 : 0),
      duration: trip,
      curve: page.curve,
      builder: (context, value, _) => CustomPaint(
        size: Size.infinite,
        painter: _TripPainter(
          at: value.clamp(0.0, 1.0),
          track: scheme.outlineVariant,
          ends: scheme.onSurfaceVariant,
          cover: scheme.primary,
        ),
      ),
    );
  }
}

class _TripPainter extends CustomPainter {
  _TripPainter({
    required this.at,
    required this.track,
    required this.ends,
    required this.cover,
  });

  final double at;
  final Color track;
  final Color ends;
  final Color cover;

  @override
  void paint(Canvas canvas, Size size) {
    final side = (size.height * 0.6).clamp(16.0, 24.0);
    final y = size.height / 2;
    final from = side / 2;
    final to = size.width - side / 2;
    _line(canvas, Offset(from, y), to - from, track, width: 4);
    for (final x in [from, to]) {
      canvas.drawCircle(Offset(x, y), 3, Paint()..color = ends);
    }
    _square(
      canvas,
      Rect.fromCenter(
        center: Offset(lerpDouble(from, to, at)!, y),
        width: side,
        height: side,
      ),
      Paint()..color = cover,
      side * 0.25,
    );
  }

  @override
  bool shouldRepaint(_TripPainter old) =>
      old.at != at ||
      old.track != track ||
      old.ends != ends ||
      old.cover != cover;
}

/// List rows passing under a bottom bar that is either frosted, the rows
/// blurred through it, or solid.
class BlurPreview extends StatelessWidget {
  const BlurPreview({super.key, required this.frosted});

  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = _Ink.of(scheme);
    return SettingsPreviewMotion<double>(
      value: frosted ? 1 : 0,
      lerp: (a, b, t) => lerpDouble(a, b, t)!,
      builder: (context, value) {
        final frost = value.clamp(0.0, 1.0);
        final bar = ColoredBox(
          color: scheme.surfaceContainerHighest.withValues(
            alpha: lerpDouble(1, 0.55, frost)!,
          ),
          child: CustomPaint(painter: _BarDotsPainter(ink: ink)),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(painter: _RowsPainter(ink: ink)),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 26,
                child: ClipRect(
                  child: frost > 0.01
                      ? BackdropFilter(
                          filter: ImageFilter.blur(
                            sigmaX: 6 * frost,
                            sigmaY: 6 * frost,
                          ),
                          child: bar,
                        )
                      : bar,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RowsPainter extends CustomPainter {
  _RowsPainter({required this.ink});

  final _Ink ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ink.page);
    const cover = 16.0;
    for (var row = 0; row * 22 < size.height; row++) {
      final top = 6.0 + row * 22;
      _square(
        canvas,
        Rect.fromLTWH(12, top, cover, cover),
        Paint()..color = row.isEven ? ink.accent : ink.soft,
        3,
      );
      _line(canvas, Offset(36, top + 5), size.width * 0.42, ink.text, width: 3);
      _line(
        canvas,
        Offset(36, top + 12),
        size.width * 0.24,
        ink.quiet,
        width: 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(_RowsPainter old) => old.ink != ink;
}

class _BarDotsPainter extends CustomPainter {
  _BarDotsPainter({required this.ink});

  final _Ink ink;

  @override
  void paint(Canvas canvas, Size size) {
    for (var tab = 0; tab < 4; tab++) {
      canvas.drawCircle(
        Offset(size.width * (0.125 + tab * 0.25), size.height / 2),
        3,
        Paint()..color = tab == 0 ? ink.accent : ink.quiet,
      );
    }
  }

  @override
  bool shouldRepaint(_BarDotsPainter old) => old.ink != ink;
}

/// Large letters in the font the app is drawn in now, beside its [name].
class FontSamplePreview extends StatelessWidget {
  const FontSamplePreview({super.key, required this.sample, this.name});

  final String sample;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Text(
          sample,
          style: theme.textTheme.displaySmall?.copyWith(
            color: theme.colorScheme.onSurface,
            fontWeight: FontWeight.w500,
            height: 1,
          ),
        ),
        if (name case final name?) ...[
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
