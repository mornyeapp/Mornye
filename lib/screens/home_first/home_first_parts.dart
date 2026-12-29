import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// Reduced motion.
const homeFirstStill = AppMotionSpec(Duration.zero, Curves.linear);

/// Rises into place with the first picture.
class HomeFirstArrive extends StatelessWidget {
  const HomeFirstArrive({super.key, required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatial(context, homeFirstStill);
    return ExcludeSemantics(
      excluding: !shown,
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: motion.duration * .6,
        curve: Curves.easeOut,
        child: AnimatedSlide(
          offset: shown ? Offset.zero : const Offset(0, .3),
          duration: motion.duration,
          curve: motion.curve,
          child: child,
        ),
      ),
    );
  }
}

/// New words rise into the place of the old ones.
class HomeFirstSwap extends StatelessWidget {
  const HomeFirstSwap({
    super.key,
    this.alignment = Alignment.center,
    required this.child,
  });

  final AlignmentGeometry alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.effects(context, homeFirstStill);
    return AnimatedSwitcher(
      duration: motion.duration,
      reverseDuration: motion.duration * .6,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) =>
          Stack(alignment: alignment, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final arrives = child.key == this.child.key;
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) => Opacity(
            opacity: animation.value,
            child: Transform.translate(
              offset: Offset(0, (1 - animation.value) * (arrives ? 12 : -8)),
              child: child,
            ),
          ),
        );
      },
      child: child,
    );
  }
}
