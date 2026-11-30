import 'package:material_ui/material_ui.dart';

/// The glyph for shrinking into the mini player: a window outline with an
/// arrow into a small solid window over its lower corner. The icon sets have
/// no such glyph. Sized by width and colored by the icon theme, as an [Icon].
class MiniPlayerGlyph extends StatelessWidget {
  const MiniPlayerGlyph({super.key, this.width = 22, this.color});

  final double width;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final base = color ?? theme.color ?? const Color(0xFF000000);
    final opacity = theme.opacity ?? 1;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, width * _MiniPlayerPainter.height / 22),
        painter: _MiniPlayerPainter(
          opacity == 1 ? base : base.withValues(alpha: base.a * opacity),
        ),
      ),
    );
  }
}

class _MiniPlayerPainter extends CustomPainter {
  const _MiniPlayerPainter(this.color);

  final Color color;

  /// The drawing's box is 22 by [height] points, as measured at 2x.
  static const height = 17.5;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / 22)
      // Measured: the reference's glyph sits a quarter point low.
      ..translate(0, 0.25);
    final fill = Paint()..color = color;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas
      ..drawRRect(
        RRect.fromLTRBR(
          0.975,
          0.95,
          16.725,
          12.85,
          const Radius.circular(1.75),
        ),
        line,
      )
      ..drawRRect(
        RRect.fromLTRBR(7.825, 6.7, 21.825, 17.35, const Radius.circular(2.6)),
        fill,
      )
      ..drawLine(
        const Offset(3.55, 3.5),
        const Offset(5.5, 5.45),
        Paint()
          ..color = color
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round,
      );
    // The arrowhead is filled and stroked with a round join for its soft
    // corners.
    final head = Path()
      ..moveTo(6.25, 3.7)
      ..lineTo(6.25, 6.35)
      ..lineTo(3.7, 6.35)
      ..close();
    canvas
      ..drawPath(head, fill)
      ..drawPath(
        head,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_MiniPlayerPainter oldDelegate) =>
      color != oldDelegate.color;
}
