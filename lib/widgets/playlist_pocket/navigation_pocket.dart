import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';

/// A pocket among the places of a sidebar or bar, with a badge on its corner
/// while its playlist plays. It grows under songs held [over] it.
class NavigationPocket extends StatelessWidget {
  const NavigationPocket({
    super.key,
    this.over = false,
    this.playing = false,
    required this.child,
  });

  final bool over;
  final bool playing;

  /// The pocket, which fills the square this is given.
  final Widget child;

  static const _badge = 18.0;

  @override
  Widget build(BuildContext context) {
    const still = AppMotionSpec(Duration.zero, Curves.linear);
    final move = AppMotion.spatialFast(context, still);
    final fade = AppMotion.effectsFast(context, still);
    final scheme = Theme.of(context).colorScheme;
    return AnimatedScale(
      scale: over ? 1.3 : 1,
      alignment: Alignment.bottomCenter,
      duration: move.duration,
      curve: move.curve,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: playing ? 1 : 0),
        duration: move.duration,
        curve: move.curve,
        builder: (context, grown, pocket) => Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            ClipPath(
              clipper: _BadgeRoom(grown, Directionality.of(context)),
              clipBehavior: grown > 0 ? Clip.antiAlias : Clip.none,
              child: pocket,
            ),
            PositionedDirectional(
              end: -_BadgeRoom.past.dx,
              bottom: -_BadgeRoom.past.dy,
              child: Transform.scale(
                scale: math.max(0, grown),
                child: AnimatedOpacity(
                  key: const ValueKey('navigation-pocket-playing'),
                  opacity: playing ? 1 : 0,
                  duration: fade.duration,
                  curve: fade.curve,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: const CircleBorder(),
                      color: scheme.primary,
                    ),
                    child: SizedBox.square(
                      dimension: _badge,
                      child: AppIcon(
                        Icons.graphic_eq,
                        size: 13,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

/// Leaves room around the badge, so that whatever lies behind the pocket
/// parts the two.
class _BadgeRoom extends CustomClipper<Path> {
  const _BadgeRoom(this.grown, this.direction);

  final double grown;
  final TextDirection direction;

  /// How far the badge stands out of the pocket's lower corner.
  static const past = Offset(4, 3);
  static const _room = 2.0;

  @override
  Path getClip(Size size) {
    const half = NavigationPocket._badge / 2;
    final fromEnd = half - past.dx;
    return Path()
      ..fillType = PathFillType.evenOdd
      // The covers and a pocket that jumps reach out of the square.
      ..addRect((Offset.zero & size).inflate(size.longestSide))
      ..addOval(
        Rect.fromCircle(
          center: Offset(
            direction == TextDirection.rtl ? fromEnd : size.width - fromEnd,
            size.height + past.dy - half,
          ),
          radius: math.max(0, grown) * (half + _room),
        ),
      );
  }

  @override
  bool shouldReclip(_BadgeRoom oldClipper) =>
      grown != oldClipper.grown || direction != oldClipper.direction;
}
