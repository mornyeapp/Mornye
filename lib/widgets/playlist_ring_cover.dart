import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// A playlist's cover in a navigation bar: a rounded square that turns into
/// a disc while [round], and sits inside a ring while the playlist plays.
class PlaylistRingCover extends StatelessWidget {
  const PlaylistRingCover({
    super.key,
    required this.size,
    required this.radius,
    required this.round,
    required this.playing,
    required this.child,
  });

  /// The cover alone; the ring takes [ringSizeFor] in all.
  final double size;

  /// The square's corners.
  final double radius;
  final bool round;
  final bool playing;
  final Widget child;

  static double ringSizeFor(double size) => size + 8;

  @override
  Widget build(BuildContext context) {
    const still = AppMotionSpec(Duration.zero, Curves.linear);
    final move = AppMotion.spatialFast(context, still);
    final fade = AppMotion.effectsFast(context, still);
    final ringSize = ringSizeFor(size);
    return SizedBox.square(
      dimension: ringSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedScale(
            scale: playing ? 1 : size / ringSize,
            duration: move.duration,
            curve: move.curve,
            child: AnimatedOpacity(
              key: const ValueKey('desktop-rail-playing'),
              opacity: playing ? 1 : 0,
              duration: fade.duration,
              curve: fade.curve,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: CircleBorder(
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    ),
                  ),
                ),
                child: SizedBox.square(dimension: ringSize),
              ),
            ),
          ),
          TweenAnimationBuilder<double>(
            tween: Tween(end: round ? size / 2 : radius),
            duration: move.duration,
            curve: move.curve,
            builder: (context, radius, cover) => ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: cover,
            ),
            child: SizedBox.square(dimension: size, child: child),
          ),
        ],
      ),
    );
  }
}
