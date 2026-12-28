import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_shares.dart';
import 'package:mornye/screens/listening_statistics/mornye/share_dot.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/mornye_chrome.dart' show MornyeGlassPanel;

/// The small card that says who filled the bar under the mouse. It stands
/// over a low bar and beside a tall one.
class ChartCallout extends StatefulWidget {
  const ChartCallout({
    super.key,
    required this.shares,
    required this.pointed,
    required this.words,
    required this.plot,
    required this.below,
    required this.width,
    required this.barWidth,
    required this.top,
  });

  final ListeningShares shares;
  final ValueListenable<int?> pointed;
  final ListeningWords words;

  /// The height of the tallest bar and of the words under it.
  final double plot;
  final double below;

  /// The room the bars share.
  final double width;
  final double barWidth;

  /// The time the full height stands for.
  final double Function() top;

  @override
  State<ChartCallout> createState() => _ChartCalloutState();
}

class _ChartCalloutState extends State<ChartCallout> {
  static const double _width = 224;
  static const double _gap = 12;

  /// How far it may reach above the plot.
  static const double _over = 40;

  /// The bar it spoke about last, for as long as it fades.
  int? _shown;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.pointed,
    builder: (context, pointed, _) {
      final bars = widget.shares.bars.length;
      final fresh = _shown == null;
      if (pointed != null && pointed < bars) {
        _shown = pointed;
      } else if (_shown case final shown? when shown >= bars) {
        _shown = null;
      }
      final bar = _shown;
      if (bar == null) return const SizedBox.shrink();
      final up = pointed != null;
      final slot = widget.width / bars;
      final thick = math.min(widget.barWidth, slot * .64);
      final tall = math.min(
        widget.shares.time(bar: bar) / widget.top() * widget.plot,
        widget.plot,
      );
      final width = _width + ListeningLook.grown(context, 60);
      final height = _heightOf(context, bar);
      final middle = (bar + .5) * slot;
      final over = tall + _gap + height < widget.plot + _over;
      final after = middle + thick / 2 + _gap;
      final start = over
          ? (middle - width / 2).clamp(0.0, math.max(0.0, widget.width - width))
          : after + width < widget.width
          ? after
          : middle - thick / 2 - _gap - width;
      final bottom =
          widget.below + (over ? tall + _gap : math.max(0.0, tall - height));
      final still = MediaQuery.disableAnimationsOf(context);
      final move = still || fresh || !up
          ? const AppMotionSpec(Duration.zero, Curves.linear)
          : MornyeMotion.fast;
      final fade = up ? MornyeMotion.effectsFast : MornyeMotion.effects;
      return AnimatedPositionedDirectional(
        duration: move.duration,
        curve: move.curve,
        start: start.toDouble(),
        bottom: bottom.toDouble(),
        width: width,
        height: height,
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: up ? 1 : 0),
              duration: fade.duration,
              curve: fade.curve,
              onEnd: () {
                if (widget.pointed.value == null && mounted) {
                  setState(() => _shown = null);
                }
              },
              builder: (context, shown, child) => Opacity(
                opacity: shown.clamp(0, 1),
                child: Transform.scale(
                  scale: still ? 1 : .94 + .06 * shown,
                  alignment: Alignment.bottomCenter,
                  child: child,
                ),
              ),
              child: MornyeGlassPanel.desktopPanel(
                radius: 16,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
                  // The panel is still growing when a day has more parts.
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    maxHeight: double.infinity,
                    child: _card(context, bar),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  static TextStyle _small(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall!.copyWith(
        fontSize: 12,
        height: 19 / 12,
        letterSpacing: 0,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  double _heightOf(BuildContext context, int bar) {
    final lines = 1 + widget.shares.of(bar).where((time) => time > 0).length;
    final scaler = MediaQuery.textScalerOf(context);
    return 11 +
        12 +
        6 +
        lines * (scaler.scale(12) * 19 / 12).ceilToDouble() +
        (scaler.scale(17) * 22 / 17).ceilToDouble();
  }

  Widget _card(BuildContext context, int bar) {
    final theme = Theme.of(context);
    final words = widget.words;
    final shares = widget.shares;
    final small = _small(context);
    final strong = small.copyWith(color: theme.colorScheme.onSurface);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          words.bar(shares.spans.chart.window, bar),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: small,
        ),
        Text(
          words.time(shares.time(bar: bar)),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: strong.copyWith(
            fontSize: 17,
            height: 22 / 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        for (final (share, time) in shares.of(bar).indexed)
          if (time > 0)
            Row(
              children: [
                ShareDot(share: share, size: 8),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    shares.names.elementAtOrNull(share) ??
                        words.l10n.listeningStatsOthers,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: strong,
                  ),
                ),
                const SizedBox(width: 8),
                Text(words.time(time), style: small),
              ],
            ),
      ],
    );
  }
}
