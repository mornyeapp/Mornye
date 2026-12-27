import 'package:flutter/widgets.dart';
import 'package:mornye/theme/app_motion.dart';

/// Moves to a new height of [child] instead of jumping there. Without motion
/// it steps aside: an [AnimatedSize] of no duration dirties itself in layout.
class EasedSize extends StatelessWidget {
  const EasedSize({
    super.key,
    this.alignment = Alignment.topCenter,
    this.clipBehavior = Clip.hardEdge,
    required this.child,
  });

  final AlignmentGeometry alignment;
  final Clip clipBehavior;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.surface(context);
    if (motion.duration == Duration.zero) return child;
    return AnimatedSize(
      duration: motion.duration,
      curve: motion.curve,
      alignment: alignment,
      clipBehavior: clipBehavior,
      child: child,
    );
  }
}
