import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/widgets/motion/brand_mark.dart';

/// The app's icon as a small picture: [icon]'s background as a rounded tile
/// with the brand mark drawn on it, so it is sharp at any size.
class AppIconMark extends StatelessWidget {
  const AppIconMark({super.key, required this.icon, this.size = 32});

  final AppIconVariant icon;
  final double size;

  /// The tile's corner radius at [size], as the launcher icon has it.
  static double cornerRadius(double size) => size * 20 / 64;

  /// The mark's height as a part of the icon's side, as the launcher icon
  /// has it.
  static const double markHeight = 0.55;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _AppIconMarkPainter(icon),
    ),
  );
}

class _AppIconMarkPainter extends CustomPainter {
  const _AppIconMarkPainter(this.icon);

  final AppIconVariant icon;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & Size.square(side),
        Radius.circular(AppIconMark.cornerRadius(side)),
      ),
      Paint()..color = icon.background,
    );
    final height = side * AppIconMark.markHeight;
    final width = height * BrandMark.aspectRatio;
    BrandMark.paint(
      canvas,
      Offset((side - width) / 2, (side - height) / 2),
      height,
      icon.mark,
    );
  }

  @override
  bool shouldRepaint(_AppIconMarkPainter oldDelegate) =>
      icon != oldDelegate.icon;
}
