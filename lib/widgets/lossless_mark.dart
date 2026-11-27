import 'package:material_ui/material_ui.dart';

/// The mark for lossless audio in the Mornye player's quality plate: three
/// waves wound into one, a picture drawn in [color]. [size] is its height.
class LosslessMark extends StatelessWidget {
  const LosslessMark({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  static const asset = 'assets/images/lossless_mark.png';

  /// The picture's width over its height.
  static const aspect = 330 / 198;

  @override
  Widget build(BuildContext context) => Image.asset(
    asset,
    width: size * aspect,
    height: size,
    color: color,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
}
