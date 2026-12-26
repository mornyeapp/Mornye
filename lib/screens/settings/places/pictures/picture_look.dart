import 'package:material_ui/material_ui.dart';

/// The colours and type a picture is drawn with.
@immutable
class PictureLook {
  const PictureLook({
    required this.scheme,
    required this.fontFamily,
    required this.computer,
    required this.tablet,
    required this.still,
    required this.textDirection,
    this.pixelRatio = 1,
  });

  final ColorScheme scheme;

  /// The app's own text family.
  final String? fontFamily;

  /// Draws the app as a window instead of a phone.
  final bool computer;
  final bool tablet;

  /// Reduced motion: everything is at its target and nothing drifts.
  final bool still;
  final TextDirection textDirection;
  final double pixelRatio;

  bool get isDark => scheme.brightness == Brightness.dark;

  @override
  bool operator ==(Object other) =>
      other is PictureLook &&
      other.scheme == scheme &&
      other.fontFamily == fontFamily &&
      other.computer == computer &&
      other.tablet == tablet &&
      other.still == still &&
      other.textDirection == textDirection &&
      other.pixelRatio == pixelRatio;

  @override
  int get hashCode => Object.hash(
    scheme,
    fontFamily,
    computer,
    tablet,
    still,
    textDirection,
    pixelRatio,
  );
}
