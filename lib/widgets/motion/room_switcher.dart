import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// Opens and closes the room of a part that comes and goes, so what lies
/// under it slides instead of jumping. A null [child] takes no height.
/// The first child is there at once, and reduced motion cuts.
class RoomSwitcher extends StatelessWidget {
  const RoomSwitcher({super.key, required this.child, this.fillsWidth = true});

  final Widget? child;

  /// False inside a row, where an empty part takes no width either.
  final bool fillsWidth;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.surface(context);
    return AnimatedSwitcher(
      duration: motion.duration,
      switchInCurve: motion.curve,
      switchOutCurve: motion.curve.flipped,
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.topCenter,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: child ?? SizedBox(width: fillsWidth ? double.infinity : 0),
    );
  }
}
