import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';

/// A count that keeps up with the bars and never passes its goal.
class _CountCurve extends Curve {
  const _CountCurve();

  static const length = Duration(milliseconds: 900);

  @override
  double transformInternal(double t) => springAt(
    t * length.inMilliseconds / 1000,
    stiffness: 130,
    damping: .98,
  ).clamp(0, 1);
}

/// The page's figure, which counts to its next value. Its digits are large
/// and its units small, in whatever order the language sets them.
class RollingTime extends StatelessWidget {
  const RollingTime({super.key, required this.milliseconds, this.size = 60});

  static final _digits = RegExp(r'\d+');

  final int milliseconds;

  /// The font size of the digits.
  final double size;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = Theme.of(context).textTheme.displayLarge?.copyWith(
      fontSize: size,
      height: 1.1,
      letterSpacing: -size / 30,
      fontWeight: FontWeight.w800,
    );
    final unit = style?.copyWith(
      fontSize: (size * .52).roundToDouble(),
      letterSpacing: -.6,
      fontWeight: FontWeight.w700,
    );
    Text figure(String text, TextStyle? digits) {
      final spans = <TextSpan>[];
      var from = 0;
      for (final match in _digits.allMatches(text)) {
        if (from < match.start) {
          spans.add(
            TextSpan(text: text.substring(from, match.start), style: unit),
          );
        }
        spans.add(TextSpan(text: match[0]));
        from = match.end;
      }
      if (from < text.length) {
        spans.add(TextSpan(text: text.substring(from), style: unit));
      }
      return Text.rich(
        TextSpan(children: spans),
        maxLines: 1,
        softWrap: false,
        style: digits,
      );
    }

    final label = listeningTime(l10n, milliseconds);
    final end = figure(label, style);
    // Even digits hold still while they count, and leave gaps around a 1
    // once they stand. Most of a small change already reads as its goal.
    final counting = style?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final close = math.max(60000, milliseconds * .002);
    String? previous;
    late Text current;
    final time = MaterialMotionScope.allows(context, MaterialMotionTier.mid)
        ? TweenAnimationBuilder<double>(
            tween: Tween(end: milliseconds.toDouble()),
            duration: MotionPace.duration(_CountCurve.length),
            curve: const _CountCurve(),
            child: end,
            builder: (context, value, child) {
              if ((value - milliseconds).abs() < close) return child!;
              final text = listeningTime(l10n, math.max(0, value.round()));
              if (text != previous) {
                previous = text;
                current = figure(text, counting);
              }
              return current;
            },
          )
        : end;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        // A long time gets smaller to fit, in a line that keeps its height.
        height: heightOf(context, size),
        alignment: AlignmentDirectional.centerStart,
        child: RepaintBoundary(
          child: FittedBox(fit: BoxFit.scaleDown, child: time),
        ),
      ),
    );
  }

  /// The height of the figure's line at [size].
  static double heightOf(BuildContext context, double size) =>
      math.min(MediaQuery.textScalerOf(context).scale(size), size * 1.4) * 1.1;
}
