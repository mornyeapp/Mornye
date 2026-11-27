import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The app's own mark for lossless audio: one unbroken wave that swells and
/// settles, drawn as a single round-ended line. [size] is its height; it is
/// half as wide again.
class LosslessWaveGlyph extends StatelessWidget {
  const LosslessWaveGlyph({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  /// How many whole waves the line makes.
  static const cycles = 2.5;

  /// The line through a box of [size], left to right.
  static Path wave(Size size, double stroke) {
    // Enough points that the eye sees a curve at every size it is used.
    const steps = 48;
    final reach = (size.height - stroke) / 2;
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      // Largest in the middle, at rest where it starts and ends.
      final swell = math.pow(math.sin(math.pi * t), 0.8);
      final x = stroke / 2 + (size.width - stroke) * t;
      final y =
          size.height / 2 - reach * swell * math.sin(2 * math.pi * cycles * t);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    return path;
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(size * 1.5, size),
      painter: _WavePainter(color),
    ),
  );
}

class _WavePainter extends CustomPainter {
  const _WavePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.height / 9;
    canvas.drawPath(
      LosslessWaveGlyph.wave(size, stroke),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_WavePainter oldDelegate) => color != oldDelegate.color;
}
