import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// The app's glyphs as pictures that can be drawn in any size and colour
/// without a layout of their own.
class StageGlyphs {
  static const _size = 48.0;

  final _painters = <IconData, TextPainter>{};

  TextPainter _painterOf(IconData icon) => _painters[icon] ??= TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: _size,
        fontVariations: const [ui.FontVariation('FILL', 1)],
        color: const Color(0xFFFFFFFF),
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  /// Draws [icon] around [middle], [size] wide.
  void paint(
    Canvas canvas,
    IconData icon,
    Color color,
    Offset middle,
    double size,
  ) {
    if (size <= 0 || color.a <= 0) return;
    final painter = _painterOf(icon);
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..scale(size / _size)
      ..saveLayer(
        Rect.fromCircle(center: Offset.zero, radius: _size),
        Paint()..colorFilter = ColorFilter.mode(color, BlendMode.srcIn),
      );
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas
      ..restore()
      ..restore();
  }

  void dispose() {
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
  }
}
