import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/pictures/picture_look.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_symbols.dart';

/// Words and glyphs laid out once and drawn in any size.
///
/// Everything is laid out [_size] tall and scaled by the canvas, so a word
/// that grows or moves with a spring needs no new layout.
class PictureType {
  static const _size = 40.0;
  static const _most = 420;

  final _painters = <Object, TextPainter>{};
  final _widths = <(String, int), double>{};
  String? _family;
  TextDirection _direction = TextDirection.ltr;

  /// Forgets what was laid out in another font.
  void dress(PictureLook look) {
    if (look.fontFamily == _family && look.textDirection == _direction) return;
    _family = look.fontFamily;
    _direction = look.textDirection;
    _clear();
    _widths.clear();
  }

  TextPainter _kept(Object key, TextPainter Function() create) {
    final known = _painters.remove(key);
    if (known != null) return _painters[key] = known;
    if (_painters.length >= _most) {
      _painters.remove(_painters.keys.first)!.dispose();
    }
    return _painters[key] = create();
  }

  TextPainter _word(String text, int weight, Color color, double maxWidth) =>
      _kept((text, weight, color, maxWidth), () {
        return TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              fontFamily: _family,
              fontSize: _size,
              fontWeight: FontWeight(weight),
              fontVariations: _family == AppTheme.bundledFontFamily
                  ? const [ui.FontVariation('ROND', AppTheme.brandRoundness)]
                  : null,
              letterSpacing: _size * -.012,
              color: color,
            ),
          ),
          textDirection: _direction,
          textScaler: TextScaler.noScaling,
          maxLines: 1,
          ellipsis: maxWidth.isFinite ? '\u2026' : null,
        )..layout(maxWidth: maxWidth);
      });

  /// The width of [text] at [size].
  double widthOf(String text, double size, int weight) {
    if (_widths.length > 600) _widths.clear();
    final width = _widths[(text, weight)] ??= _word(
      text,
      weight,
      const Color(0xFF000000),
      double.infinity,
    ).width;
    return width * size / _size;
  }

  /// Draws [text] on the baseline at [y]. [x] is its start, or its middle
  /// with [centered]. Gives back its width.
  double paint(
    Canvas canvas,
    String text,
    double x,
    double y,
    double size,
    int weight,
    Color color, {
    bool centered = false,
    double maxWidth = double.infinity,
  }) {
    if (text.isEmpty || size < 1 || maxWidth <= 0 || color.a <= 0) return 0;
    final scale = size / _size;
    // In steps, so a box that grows does not lay out its text every frame.
    final painter = _word(
      text,
      weight,
      color,
      widthOf(text, size, weight) <= maxWidth
          ? double.infinity
          : (maxWidth / scale / 8).floorToDouble() * 8,
    );
    final width = painter.width * scale;
    canvas
      ..save()
      ..translate(centered ? x - width / 2 : x, y)
      ..scale(scale);
    painter.paint(
      canvas,
      Offset(
        0,
        -painter.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      ),
    );
    canvas.restore();
    return width;
  }

  /// Draws [icon] around the origin of [canvas], [size] wide.
  void paintGlyph(Canvas canvas, IconData icon, double size, Color color) {
    if (size < .5 || color.a <= 0) return;
    final painter = _kept((icon, color), () {
      final glyph = materialSymbolFor(icon)?.icon ?? icon;
      return TextPainter(
        text: TextSpan(
          text: String.fromCharCode(glyph.codePoint),
          style: TextStyle(
            fontFamily: glyph.fontFamily,
            package: glyph.fontPackage,
            fontSize: _size,
            fontVariations: const [ui.FontVariation('FILL', 1)],
            color: color,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
      )..layout();
    });
    canvas
      ..save()
      ..scale(size / _size);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
  }

  void _clear() {
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
  }

  void dispose() => _clear();
}
