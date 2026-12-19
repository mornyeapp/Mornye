import 'package:material_ui/material_ui.dart';

/// The app's mark: an arrow between two short bars, drawn from the strokes
/// of `assets/brand/logo/svg/mornye-mark-white.svg`.
///
/// Drawn rather than decoded, so it is sharp at any size and on screen in
/// the first frame that asks for it.
abstract final class BrandMark {
  /// Width over height of the mark's box, as in the supplied artwork.
  static const double aspectRatio = _width / _height;

  // The artwork's box and strokes, in its own units.
  static const double _left = 31;
  static const double _top = 23;
  static const double _width = 38;
  static const double _height = 50;
  static const double _stroke = 7;

  static final Path _strokes = Path()
    ..moveTo(50, 27)
    ..lineTo(50, 68)
    ..moveTo(38, 57)
    ..lineTo(50, 69)
    ..lineTo(62, 57)
    ..moveTo(35, 36)
    ..lineTo(35, 46)
    ..moveTo(65, 36)
    ..lineTo(65, 46);

  /// Paints the mark [height] tall with its box's top left at [topLeft].
  /// A [blurSigma] above zero softens it, in logical pixels.
  static void paint(
    Canvas canvas,
    Offset topLeft,
    double height,
    Color color, {
    double blurSigma = 0,
  }) {
    if (height <= 0 || color.a == 0) return;
    final scale = height / _height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (blurSigma > 0.05) {
      // In the artwork's units, so the blur keeps its size as it scales.
      paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blurSigma / scale);
    }
    canvas
      ..save()
      ..translate(topLeft.dx, topLeft.dy)
      ..scale(scale)
      ..translate(-_left, -_top)
      ..drawPath(_strokes, paint)
      ..restore();
  }
}
