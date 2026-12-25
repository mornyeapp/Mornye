import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/theme/material_symbols.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_window.dart';

/// A phone's colours and, on a computer, the surrounding window.
typedef _Ink = ({
  Color page,
  Color frame,
  Color accent,
  Color soft,
  Color fill,
  Color text,
  Color quiet,
  Color chosen,
  Color onChosen,
  SettingsWindowInk? window,
});

_Ink _inkOf(BuildContext context, {bool phoneOnly = false}) {
  final scheme = Theme.of(context).colorScheme;
  return (
    page: scheme.surface,
    frame: scheme.outlineVariant,
    accent: scheme.primary,
    soft: scheme.primaryContainer,
    fill: scheme.surfaceContainerHighest,
    text: scheme.onSurface,
    quiet: scheme.onSurfaceVariant,
    chosen: scheme.secondaryContainer,
    onChosen: scheme.onSecondaryContainer,
    window: !phoneOnly && isDesktopPlatform
        ? SettingsWindowInk.of(scheme)
        : null,
  );
}

extension on _Ink {
  /// A cover's colour, so neighbours differ.
  Color art(int index) => index.isEven ? accent : soft;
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

/// Paints what follows at [alpha], or as it is when that is whole.
void _fade(Canvas canvas, double alpha, void Function() paint) {
  if (alpha <= 0.01) return;
  final layer = alpha < 0.99;
  if (layer) {
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, alpha));
  }
  paint();
  if (layer) canvas.restore();
}

/// A phone screen's width in points. Screens are drawn in points and
/// scaled down whole, so their parts keep the app's proportions.
const double _screenWidth = 393;

/// Every small phone in this file, so they agree in size.
const Size _phoneSize = Size(57, 128);

/// A small phone at [bounds]: its page, [screen] painted in screen points
/// for a screen of the given height, and an outline that turns to the
/// chosen colour as [use] reaches 1.
void _phone(
  Canvas canvas,
  Rect bounds, {
  required _Ink ink,
  required double use,
  double radius = 10,
  required void Function(double height) screen,
}) {
  final outer = RRect.fromRectAndRadius(bounds, Radius.circular(radius));
  canvas.drawRRect(outer, Paint()..color = ink.page);
  canvas.save();
  canvas.clipRRect(outer);
  final scale = bounds.width / _screenWidth;
  canvas.translate(bounds.left, bounds.top);
  canvas.scale(scale);
  screen(bounds.height / scale);
  canvas.restore();
  canvas.drawRRect(
    outer.deflate(0.75),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Color.lerp(ink.frame, ink.accent, use.clamp(0, 1))!,
  );
}

/// The system's status bar: the time, and the battery at the far end.
void _statusBar(Canvas canvas, _Ink ink) {
  _line(canvas, const Offset(32, 22), 28, ink.quiet, width: 12);
  _square(canvas, const Rect.fromLTWH(334, 15, 32, 14), _fill(ink.quiet), 4);
}

/// The bar's destinations on a phone, in order.
enum _BarTab { home, library, radio, repo, search, settings }

/// The bar a drawing shows when it is not about the bar.
const List<double> _usualBar = [1, 1, 0, 1, 1, 0];
const List<double> _onHome = [1, 0, 0, 0, 0, 0];
typedef _Chrome = ({RRect mini, RRect bar});

/// The mini player card and the bar floating at the foot of a screen
/// [height] points tall, [inset] above the bottom edge.
_Chrome _chromeOf(double height, {double inset = 16}) {
  final bottom = height - inset - 8;
  return (
    mini: RRect.fromLTRBR(
      12,
      bottom - 136,
      381,
      bottom - 72,
      const Radius.circular(20),
    ),
    bar: RRect.fromLTRBR(
      12,
      bottom - 64,
      381,
      bottom,
      const Radius.circular(32),
    ),
  );
}

/// Where the page turns solid above the chrome.
double _chromeTop(_Chrome chrome) => chrome.mini.top - 8;

/// The mini player card above the bar. The bar holds [present]
/// destinations, [chosen] in the selected pill with its label. [glyphs]
/// draws the bar's icons; on a phone too small for them, dots stand in.
void _chrome(
  Canvas canvas,
  _Chrome chrome,
  _Ink ink, {
  List<double> present = _usualBar,
  required List<double> chosen,
  bool glyphs = false,
  double opacity = 1,
}) {
  final surface = _fill(ink.fill, opacity);
  canvas.drawRRect(chrome.mini, surface);
  canvas.drawRRect(chrome.bar, surface);
  _miniPlayer(canvas, chrome.mini.outerRect, ink);
  _barRow(canvas, chrome.bar.outerRect, ink, present, chosen, glyphs: glyphs);
}

/// The card's cover, its title over the artist, then play and next.
void _miniPlayer(Canvas canvas, Rect card, _Ink ink) {
  _square(
    canvas,
    Rect.fromLTWH(card.left + 10, card.top + 10, 44, 44),
    _fill(ink.accent),
    10,
  );
  _line(
    canvas,
    Offset(card.left + 73, card.top + 23),
    110,
    ink.text,
    width: 14,
  );
  _line(
    canvas,
    Offset(card.left + 72, card.top + 42),
    56,
    ink.quiet,
    width: 11,
  );
  final mid = card.center.dy;
  final paint = _fill(ink.text);
  final play = card.right - 76;
  canvas.drawPath(
    Path()
      ..moveTo(play - 7, mid - 10)
      ..lineTo(play + 10, mid)
      ..lineTo(play - 7, mid + 10)
      ..close(),
    paint,
  );
  final next = card.right - 28;
  canvas.drawPath(
    Path()
      ..moveTo(next - 9, mid - 8)
      ..lineTo(next + 3, mid)
      ..lineTo(next - 9, mid + 8)
      ..close(),
    paint,
  );
  canvas.drawRect(Rect.fromLTWH(next + 4, mid - 8, 3.5, 16), paint);
}

IconData _barIcon(_BarTab tab, {required bool selected}) => switch (tab) {
  _BarTab.home => selected ? Icons.home : Icons.home_outlined,
  _BarTab.library =>
    selected ? Icons.library_music : Icons.library_music_outlined,
  _BarTab.radio => selected ? Icons.radio : Icons.radio_outlined,
  _BarTab.repo => selected ? Icons.extension : Icons.extension_outlined,
  _BarTab.search => Icons.search,
  _BarTab.settings => selected ? Icons.settings : Icons.settings_outlined,
};

/// The bar's row as the app lays it out: the chosen destination takes a
/// pill wide enough for its label, the others share what is left.
void _barRow(
  Canvas canvas,
  Rect bar,
  _Ink ink,
  List<double> present,
  List<double> chosen, {
  required bool glyphs,
}) {
  const pill = 112.0;
  var count = 0.0;
  var picked = 0.0;
  for (var i = 0; i < present.length; i++) {
    count += present[i];
    picked += present[i] * chosen[i];
  }
  final rest = count - picked > 0.01
      ? (bar.width - 16 - pill * picked) / (count - picked)
      : 0.0;
  final lefts = <double>[];
  final widths = <double>[];
  var x = bar.left + 8;
  for (var i = 0; i < present.length; i++) {
    final width = present[i] * (chosen[i] * pill + (1 - chosen[i]) * rest);
    lefts.add(x);
    widths.add(width);
    x += width;
  }
  var pillLeft = 0.0;
  for (var i = 0; i < chosen.length; i++) {
    pillLeft += chosen[i] * lefts[i];
  }
  final mid = bar.center.dy;
  canvas.drawRRect(
    RRect.fromLTRBR(
      pillLeft,
      mid - 24,
      pillLeft + pill,
      mid + 24,
      const Radius.circular(24),
    ),
    _fill(ink.chosen),
  );
  for (final tab in _BarTab.values) {
    final i = tab.index;
    if (present[i] <= 0.01) continue;
    final weight = chosen[i].clamp(0.0, 1.0);
    final color = Color.lerp(
      ink.quiet,
      ink.onChosen,
      weight,
    )!.withValues(alpha: present[i].clamp(0.0, 1.0));
    final center = Offset(
      lefts[i] + lerpDouble(widths[i] / 2, 28, weight)!,
      mid,
    );
    if (glyphs) {
      _glyph(canvas, _barIcon(tab, selected: weight > 0.5), center, 24, color);
    } else {
      canvas.drawCircle(center, 10, _fill(color));
    }
    _line(
      canvas,
      Offset(lefts[i] + 55, mid),
      34 * weight,
      ink.onChosen.withValues(alpha: weight),
      width: 14,
    );
  }
}

/// [icon] as the Material theme draws it, centred on [center].
void _glyph(
  Canvas canvas,
  IconData icon,
  Offset center,
  double size,
  Color color,
) {
  final symbol = materialSymbolFor(icon);
  final glyph = symbol?.icon ?? icon;
  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(glyph.codePoint),
      style: TextStyle(
        inherit: false,
        color: color,
        fontSize: size,
        height: 1,
        fontFamily: glyph.fontFamily,
        package: glyph.fontPackage,
        fontFamilyFallback: glyph.fontFamilyFallback,
        fontVariations: [
          FontVariation('FILL', (symbol?.filled ?? true) ? 1 : 0),
          FontVariation('opsz', size.clamp(20, 48).toDouble()),
        ],
      ),
    ),
  )..layout();
  painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  painter.dispose();
}

void _sectionTitle(
  Canvas canvas,
  _Ink ink,
  double top, {
  double f = 1,
  double left = 36,
}) => _line(canvas, Offset(left, top + 10 * f), 140, ink.text, width: 16 * f);

/// Home's greeting with the profile picture at its end.
/// The greeting, and the profile picture at [profile] opacity.
void _homeHeader(Canvas canvas, _Ink ink, {double profile = 1}) {
  _line(canvas, const Offset(41, 156), 180, ink.text, width: 26);
  canvas.drawCircle(const Offset(355, 156), 22, _fill(ink.soft, profile));
}

/// Where Home's sections begin under the greeting.
const double _homeStart = 184;

/// One Home section in [r], which runs the width of the page; [f] squeezes
/// it down when a drawing has more Home than room. A window's wider page
/// sets tiles in [columns] and fills each shelf to its end when [fill].
void _homeSection(
  Canvas canvas,
  HomeSection section,
  Rect r,
  double f,
  _Ink ink, {
  int columns = 2,
  bool fill = false,
}) {
  final top = r.top + 34 * f;
  void title() => _sectionTitle(canvas, ink, r.top, f: f, left: r.left + 20);
  void tiles(int rows, {required bool icon}) {
    final height = (r.bottom - top - (rows - 1) * 8 * f) / rows;
    final width = (r.width - 8 * (columns - 1)) / columns;
    for (var index = 0; index < rows * columns; index++) {
      final tile = Rect.fromLTWH(
        r.left + (index % columns) * (width + 8),
        top + (index ~/ columns) * (height + 8 * f),
        width,
        height,
      );
      _square(canvas, tile, _fill(ink.fill), 12 * f);
      final cover = icon
          ? Rect.fromLTWH(
              tile.left + 8 * f,
              tile.top + 8 * f,
              height - 16 * f,
              height - 16 * f,
            )
          : Rect.fromLTWH(tile.left, tile.top, height, height);
      _square(
        canvas,
        cover,
        _fill(icon ? ink.soft : ink.art(index + index ~/ columns)),
        (icon ? 10 : 12) * f,
      );
      _line(
        canvas,
        Offset(cover.right + 20, tile.center.dy),
        72,
        ink.text,
        width: 12 * f,
      );
    }
  }

  void shelf({bool mosaic = false}) {
    title();
    final side = 141 * f;
    final count = fill ? ((r.width + 12) / (side + 12)).floor() : 4;
    for (var index = 0; index < count; index++) {
      final cover = Rect.fromLTWH(
        r.left + index * (side + 12),
        top,
        side,
        side,
      );
      if (mosaic) {
        canvas.save();
        canvas.clipRRect(
          RRect.fromRectAndRadius(cover, Radius.circular(16 * f)),
        );
        for (var part = 0; part < 4; part++) {
          canvas.drawRect(
            Rect.fromLTWH(
              cover.left + (part % 2) * side / 2,
              cover.top + (part ~/ 2) * side / 2,
              side / 2,
              side / 2,
            ),
            _fill(ink.art(index + part + part ~/ 2)),
          );
        }
        canvas.restore();
      } else {
        _square(canvas, cover, _fill(ink.art(index)), 16 * f);
      }
      _line(
        canvas,
        Offset(cover.left + 6, cover.bottom + 16 * f),
        side * 0.55,
        ink.text,
        width: 12 * f,
      );
      _line(
        canvas,
        Offset(cover.left + 5, cover.bottom + 32 * f),
        side * 0.35,
        ink.quiet,
        width: 10 * f,
      );
    }
  }

  switch (section) {
    case HomeSection.shortcuts:
      var x = r.left;
      for (final width in const [140.0, 120.0, 130.0]) {
        _square(
          canvas,
          Rect.fromLTWH(x, r.top, width, r.height),
          _fill(ink.fill),
          r.height / 2,
        );
        canvas.drawCircle(
          Offset(x + 26, r.center.dy),
          9 * f,
          _fill(ink.accent),
        );
        _line(
          canvas,
          Offset(x + 52, r.center.dy),
          width - 74,
          ink.text,
          width: 12 * f,
        );
        x += width + 8;
      }
    case HomeSection.continueListening || HomeSection.link:
      title();
      final card = Rect.fromLTRB(r.left, top, r.right, r.bottom);
      _square(canvas, card, _fill(ink.fill), 20 * f);
      final side = card.height - 24 * f;
      final cover = Rect.fromLTWH(
        card.left + 12,
        card.top + 12 * f,
        side,
        side,
      );
      if (section == HomeSection.link) {
        canvas.drawOval(cover, _fill(ink.accent));
      } else {
        _square(canvas, cover, _fill(ink.accent), 12 * f);
        canvas.drawCircle(
          Offset(card.right - 16 - 24 * f, card.center.dy),
          24 * f,
          _fill(ink.soft),
        );
      }
      _line(
        canvas,
        Offset(cover.right + 22, card.center.dy - 10 * f),
        120,
        ink.text,
        width: 14 * f,
      );
      _line(
        canvas,
        Offset(cover.right + 21, card.center.dy + 12 * f),
        80,
        ink.quiet,
        width: 11 * f,
      );
    case HomeSection.quickPlay:
      title();
      tiles(3, icon: false);
    case HomeSection.stations:
      title();
      tiles(2, icon: true);
    case HomeSection.unfinished || HomeSection.downloads:
      title();
      final height = (r.bottom - top - 2 * f) / 2;
      for (var index = 0; index < 2; index++) {
        final row = Rect.fromLTWH(
          r.left,
          top + index * (height + 2 * f),
          r.width,
          height,
        );
        _square(canvas, row, _fill(ink.fill), (index == 0 ? 20 : 4) * f);
        final side = height - 16 * f;
        _square(
          canvas,
          Rect.fromLTWH(row.left + 12, row.top + 8 * f, side, side),
          _fill(ink.art(index)),
          12 * f,
        );
        _line(
          canvas,
          Offset(row.left + side + 34, row.center.dy),
          section == HomeSection.downloads ? 180 : 140,
          section == HomeSection.downloads ? ink.accent : ink.text,
          width: 12 * f,
        );
      }
    case HomeSection.mixes:
      shelf(mosaic: true);
    default:
      shelf();
  }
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

  @override
  bool operator ==(Object other) =>
      other is _HomeValues &&
      other.length == length &&
      listEquals(other.top, top) &&
      listEquals(other.shown, shown);

  @override
  int get hashCode =>
      Object.hash(length, Object.hashAll(top), Object.hashAll(shown));
}

/// Home over two small phones: its top under the greeting, then further
/// down. The sections of [order] that [shows] stack as Home stacks them.
class HomePreview extends StatelessWidget with SettingsMockup {
  const HomePreview({super.key, required this.order, required this.shows});

  /// The sections this style and setup have, in the person's order.
  final List<HomeSection> order;
  final bool Function(HomeSection section) shows;

  /// A section's height on a phone, in points.
  static double _height(HomeSection section) => switch (section) {
    HomeSection.shortcuts => 48,
    HomeSection.continueListening || HomeSection.link => 120,
    HomeSection.quickPlay => 206,
    HomeSection.unfinished || HomeSection.downloads => 164,
    HomeSection.stations => 162,
    _ => 213,
  };

  static const _gap = 32.0;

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
    final ink = _inkOf(context);
    return SettingsPreviewMotion<_HomeValues>(
      value: _values(),
      lerp: _HomeValues.lerp,
      builder: (context, values) => CustomPaint(
        size: Size.infinite,
        painter: _HomePainter(values: values, ink: ink),
      ),
    );
  }
}

class _HomePainter extends CustomPainter {
  _HomePainter({required this.values, required this.ink});

  final _HomeValues values;
  final _Ink ink;

  /// Where the second phone's page begins, under the status bar.
  static const _resume = 48.0;

  /// Where a window's Home sections begin, under its greeting.
  static const _windowStart = 108.0;

  void _windowHome(Canvas canvas) {
    _line(canvas, const Offset(254, 74), 190, ink.text, width: 30);
    const room = 720 - 16 - _windowStart;
    final f = values.length <= 0 ? 1.0 : (room / values.length).clamp(0.4, 1.0);
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(220, _windowStart - 8, 1280, 720));
    for (final section in HomeSection.values) {
      final shown = values.shown[section.index];
      if (shown <= 0.01) continue;
      final rect = Rect.fromLTWH(
        244,
        _windowStart + values.top[section.index] * f,
        1012,
        HomePreview._height(section) * f,
      );
      canvas.save();
      // A section leaving folds up as it fades.
      canvas.clipRect(
        Rect.fromLTWH(
          220,
          rect.top,
          1060,
          (rect.height + HomePreview._gap * f) * shown,
        ),
      );
      _fade(
        canvas,
        shown,
        () =>
            _homeSection(canvas, section, rect, f, ink, columns: 3, fill: true),
      );
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (ink.window case final window?) {
      paintSettingsWindow(
        canvas,
        settingsWindowIn(size),
        window,
        tab: SettingsWindowTab.home,
        page: _windowHome,
      );
      return;
    }
    const gap = 28.0;
    final left = (size.width - _phoneSize.width * 2 - gap) / 2;
    final top = (size.height - _phoneSize.height) / 2;
    final height = _phoneSize.height * _screenWidth / _phoneSize.width;
    final end = _chromeTop(_chromeOf(height));
    // The second phone carries on where the first one's chrome begins.
    final first = end - _homeStart;
    final room = first + end - _resume;
    final f = values.length <= 0 ? 1.0 : (room / values.length).clamp(0.4, 1.0);
    for (final (index, from) in [(0, _homeStart), (1, _resume - first)]) {
      _phone(
        canvas,
        Offset(left + index * (_phoneSize.width + gap), top) & _phoneSize,
        ink: ink,
        // Both phones are the same Home: nothing here is chosen.
        use: 0,
        screen: (height) {
          final chrome = _chromeOf(height);
          canvas.save();
          canvas.clipRect(
            Rect.fromLTRB(
              0,
              index == 0 ? _homeStart - 8 : _resume,
              _screenWidth,
              _chromeTop(chrome),
            ),
          );
          for (final section in HomeSection.values) {
            final shown = values.shown[section.index];
            if (shown <= 0.01) continue;
            final rect = Rect.fromLTWH(
              16,
              from + values.top[section.index] * f,
              361,
              HomePreview._height(section) * f,
            );
            if (rect.bottom < 0 || rect.top > height) continue;
            canvas.save();
            // A section leaving folds up as it fades.
            canvas.clipRect(
              Rect.fromLTWH(
                0,
                rect.top,
                _screenWidth,
                (rect.height + HomePreview._gap * f) * shown,
              ),
            );
            _fade(
              canvas,
              shown,
              () => _homeSection(canvas, section, rect, f, ink),
            );
            canvas.restore();
          }
          canvas.restore();
          if (index == 0) _homeHeader(canvas, ink);
          _statusBar(canvas, ink);
          _chrome(canvas, chrome, ink, chosen: _onHome);
        },
      );
    }
  }

  @override
  bool shouldRepaint(_HomePainter old) =>
      old.values != values || old.ink != ink;
}
