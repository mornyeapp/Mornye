import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The glyph for sound sent to a wireless output: a pointer under three
/// rings. The icon sets have only the one with a screen, which means video.
/// Sized and colored by the icon theme, as an [Icon] is.
class OutputWavesGlyph extends StatelessWidget {
  const OutputWavesGlyph({super.key, this.size, this.color});

  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final size = this.size ?? theme.size ?? 24;
    final base = color ?? theme.color ?? const Color(0xFF000000);
    final opacity = theme.opacity ?? 1;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _OutputWavesPainter(
          opacity == 1 ? base : base.withValues(alpha: base.a * opacity),
        ),
      ),
    );
  }
}

class _OutputWavesPainter extends CustomPainter {
  const _OutputWavesPainter(this.color);

  final Color color;

  /// The rings' radii in a 24 point box, and the line they are drawn with.
  static const _rings = [2.6, 5.6, 8.6];
  static const _stroke = 1.5;

  /// Half of the opening the rings leave for the pointer, from straight down.
  static const _opening = 40 * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    const center = Offset(12, 11);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    for (final radius in _rings) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        math.pi / 2 + _opening,
        2 * (math.pi - _opening),
        false,
        line,
      );
    }
    // Filled, and stroked with a round join for its soft corners.
    final pointer = Path()
      ..moveTo(12, 14.7)
      ..lineTo(17.1, 21.4)
      ..lineTo(6.9, 21.4)
      ..close();
    canvas
      ..drawPath(pointer, Paint()..color = color)
      ..drawPath(
        pointer,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_OutputWavesPainter oldDelegate) =>
      color != oldDelegate.color;
}
