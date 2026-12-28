import 'dart:math' as math;

import 'package:intl/intl.dart' show Bidi;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// A time with large digits and small units, in whatever order the language
/// sets them. A digit that changes rolls up to the next one.
class RollingFigure extends StatelessWidget {
  const RollingFigure({super.key, required this.text, required this.size});

  static final _parts = RegExp(r'\d+|\D+');

  final String text;

  /// The font size of the digits.
  final double size;

  static double heightOf(BuildContext context, double size) =>
      _scaled(context, size) + 8;

  static double _scaled(BuildContext context, double size) =>
      math.min(MediaQuery.textScalerOf(context).scale(size), size * 1.4);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final digits = theme.textTheme.displayLarge!.copyWith(
      fontSize: size,
      height: (size + 8) / size,
      letterSpacing: -.035 * size,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final units = digits.copyWith(
      fontSize: (size * .565).roundToDouble(),
      height: 1,
      letterSpacing: -.0113 * size,
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final parts = [for (final match in _parts.allMatches(text)) match[0]!];
    // Hours and minutes keep their digits apart, counted from the last.
    var number = 0;
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Container(
        height: heightOf(context, size),
        alignment: AlignmentDirectional.centerStart,
        // A long time gets smaller to fit, in a line that keeps its height.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: MediaQuery.withNoTextScaling(
            child: SizedBox(
              height: size + 8,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                textDirection: Bidi.hasAnyRtl(text)
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                children: [
                  for (final part in parts)
                    if (int.tryParse(part) == null)
                      Text(part, style: units)
                    else
                      _RollingNumber(
                        key: ValueKey((parts.length, number++)),
                        digits: part,
                        style: digits,
                      ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RollingNumber extends StatelessWidget {
  const _RollingNumber({super.key, required this.digits, required this.style});

  final String digits;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final roll = MediaQuery.disableAnimationsOf(context)
        ? const AppMotionSpec(Duration.zero, Curves.linear)
        : MornyeMotion.standard;
    return Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        for (final (index, digit) in digits.split('').indexed)
          AnimatedSwitcher(
            key: ValueKey(digits.length - index),
            duration: roll.duration,
            switchInCurve: roll.curve,
            switchOutCurve: roll.leaving,
            transitionBuilder: (child, shown) =>
                _Roll(shown: shown, child: child),
            child: Text(digit, key: ValueKey(digit), style: style),
          ),
      ],
    );
  }
}

/// A digit that comes up from below and goes on up as it leaves.
class _Roll extends AnimatedWidget {
  const _Roll({required Animation<double> shown, required this.child})
    : super(listenable: shown);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animation = listenable as Animation<double>;
    final shown = animation.value.clamp(0.0, 1.0);
    final away =
        16 *
        (1 - shown) *
        (animation.status == AnimationStatus.reverse ? -1 : 1);
    return Opacity(
      opacity: shown,
      child: Transform.translate(
        offset: Offset(0, away),
        child: Transform.scale(scale: .8 + .2 * shown, child: child),
      ),
    );
  }
}
