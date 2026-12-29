part of 'desk_devices_picture.dart';

enum _Foot { share, together, hint }

/// A device under its shape.
@immutable
class _Device {
  const _Device({
    required this.name,
    required this.state,
    this.selected = false,
    this.moves = false,
    this.onTap,
  });

  final String name;
  final String state;

  /// Whether the music plays on it.
  final bool selected;

  /// Whether a click moves the music here.
  final bool moves;
  final VoidCallback? onTap;
}

class _Label extends StatelessWidget {
  const _Label({required this.device});

  final _Device device;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        _TextSwap(
          device.name,
          maxLines: 1,
          style: theme.textTheme.titleMedium!.copyWith(
            fontSize: 16,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: scheme.onPrimaryContainer,
          ),
        ),
        if (device.state.isNotEmpty)
          Flexible(
            child: _TextSwap(
              device.state,
              maxLines: 2,
              style: theme.textTheme.bodySmall!.copyWith(
                fontSize: 13,
                height: 1.15,
                color: scheme.onPrimaryContainer.withValues(alpha: .78),
              ),
            ),
          ),
      ],
    );
  }
}

/// A text that fades into its next one.
class _TextSwap extends StatelessWidget {
  const _TextSwap(this.text, {required this.style, required this.maxLines});

  final String text;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return AnimatedSwitcher(
      duration: fade.duration,
      switchInCurve: fade.curve,
      switchOutCurve: fade.leaving,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [
          for (final child in previous)
            Positioned(left: 0, right: 0, top: 0, child: child),
          ?current,
        ],
      ),
      child: Text(
        text,
        key: ValueKey(text),
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: style,
      ),
    );
  }
}

/// What stands under the pair, or nothing. It comes up and leaves again, and
/// one follows the other in place.
class _FootSwap extends StatelessWidget {
  const _FootSwap({required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.surface(context);
    return AnimatedSwitcher(
      duration: motion.duration,
      switchInCurve: motion.curve,
      switchOutCurve: motion.leaving,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation.drive(
          // The spring behind it passes its end.
          Animatable.fromCallback((t) => segment(t, .2, 1)),
        ),
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, 14 * (1 - animation.value)),
            child: child,
          ),
          child: child,
        ),
      ),
      child: switch (child) {
        null => const SizedBox.expand(),
        final child => Center(key: ValueKey(child.key), child: child),
      },
    );
  }
}
