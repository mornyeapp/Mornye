import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Shares whether a row's slider is held with the value label above it.
/// Wrap a [SliderValueHeader] and its [AppSlider] in one scope.
class SliderHoldScope extends StatefulWidget {
  const SliderHoldScope({super.key, required this.child});

  final Widget child;

  /// Whether the row's slider is held, for a label that answers it.
  static ValueListenable<bool>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SliderHoldInherited>()?.held;

  /// Writes for the current row only, even when a release comes after layout.
  static ValueChanged<bool>? writerOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_SliderHoldInherited>()?.write;

  @override
  State<SliderHoldScope> createState() => _SliderHoldScopeState();
}

class _SliderHoldScopeState extends State<SliderHoldScope> {
  final _held = ValueNotifier(false);

  void _write(bool value) {
    if (mounted) _held.value = value;
  }

  @override
  void dispose() {
    _held.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _SliderHoldInherited(held: _held, write: _write, child: widget.child);
}

class _SliderHoldInherited extends InheritedWidget {
  const _SliderHoldInherited({
    required this.held,
    required this.write,
    required super.child,
  });

  final ValueNotifier<bool> held;
  final ValueChanged<bool> write;

  @override
  bool updateShouldNotify(_SliderHoldInherited oldWidget) =>
      held != oldWidget.held;
}

const _press = Springs.standardFastSpatial;
const _letGo = Springs.standardSlowSpatial;

/// Springs [hold] to 1 while a control is held and back to 0 after it is
/// let go, slower out so the release is seen; [still] jumps there.
void springHold(AnimationController hold, bool held, {required bool still}) {
  final target = held ? 1.0 : 0.0;
  if (still) {
    hold.value = target;
    return;
  }
  if (!hold.isAnimating && hold.value == target) return;
  hold.animateWith(
    SpringSimulation(
      MotionPace.spring(held ? _press : _letGo),
      hold.value,
      target,
      hold.velocity,
      snapToEnd: true,
    ),
  );
}

/// A playback time beside the seek bar. While a finger scrubs, the refreshed
/// Material look grows it from [alignment] and gives it the primary colour.
class ScrubTime extends StatelessWidget {
  const ScrubTime(
    this.text, {
    super.key,
    required this.style,
    required this.scrubbing,
    required this.alignment,
  });

  final String text;
  final TextStyle? style;
  final bool scrubbing;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) return Text(text, style: style);
    final primary = Theme.of(context).colorScheme.primary;
    return HeldEmphasis(
      held: scrubbing,
      alignment: alignment,
      scale: 1.2,
      builder: (context, t) => Text(
        text,
        style: t == 0
            ? style
            : style?.copyWith(color: Color.lerp(style?.color, primary, t)),
      ),
    );
  }
}

/// A value label that takes emphasis while its slider is held: it grows
/// from [alignment] without moving its neighbours, and [builder] colours it.
class HeldEmphasis extends StatelessWidget {
  const HeldEmphasis({
    super.key,
    required this.held,
    required this.builder,
    this.alignment = Alignment.center,
    this.scale = 1.1,
  });

  final bool held;

  /// Builds the label for how far it has taken emphasis, 0 to 1.
  final Widget Function(BuildContext context, double t) builder;
  final AlignmentGeometry alignment;
  final double scale;

  @override
  Widget build(BuildContext context) {
    const still = AppMotionSpec(Duration.zero, Curves.linear);
    // Quick to answer the finger, slower to settle once it lifts.
    final motion = held
        ? AppMotion.spatialFast(context, still)
        : AppMotion.spatialSlow(context, still);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: held ? 1 : 0),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, t, _) {
        final label = builder(context, t.clamp(0.0, 1.0));
        if (t == 0) return label;
        return Transform.scale(
          scale: 1 + (scale - 1) * t,
          alignment: alignment,
          child: label,
        );
      },
    );
  }
}
