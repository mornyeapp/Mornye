import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/settings_previews.dart';

/// The colour of the [index]th kind in a [StorageShareBar], and of its own
/// row's [StorageShareLine]: the accent in steps from full to faint.
Color storageShareColor(ColorScheme colorScheme, int index) {
  const steps = [1.0, 0.78, 0.6, 0.46, 0.35, 0.26, 0.19];
  return colorScheme.primary.withValues(alpha: steps[index % steps.length]);
}

/// One bar split into each kind's share of the space, in row order.
class StorageShareBar extends StatelessWidget {
  const StorageShareBar({super.key, required this.shares, this.height = 14});

  /// Each kind's share of the whole, together at most 1.
  final List<double> shares;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SettingsPreviewMotion<PreviewLevels>(
        value: PreviewLevels(shares),
        lerp: PreviewLevels.lerp,
        builder: (context, value) => CustomPaint(
          size: Size(double.infinity, height),
          painter: _ShareBarPainter(
            shares: value,
            rtl: Directionality.of(context) == TextDirection.rtl,
            track: colorScheme.surfaceContainerHighest,
            colors: [
              for (var i = 0; i < value.values.length; i++)
                storageShareColor(colorScheme, i),
            ],
          ),
        ),
      ),
    );
  }
}

/// A kind's own share under its row, in its colour from the bar above.
class StorageShareLine extends StatelessWidget {
  const StorageShareLine({super.key, required this.share, required this.index});

  final double share;
  final int index;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SettingsPreviewMotion<PreviewLevels>(
        value: PreviewLevels([share]),
        lerp: PreviewLevels.lerp,
        builder: (context, value) => CustomPaint(
          size: const Size(double.infinity, 4),
          painter: _ShareBarPainter(
            shares: value,
            rtl: Directionality.of(context) == TextDirection.rtl,
            track: colorScheme.surfaceContainerHighest,
            colors: [storageShareColor(colorScheme, index)],
          ),
        ),
      ),
    );
  }
}

class _ShareBarPainter extends CustomPainter {
  _ShareBarPainter({
    required this.shares,
    required this.rtl,
    required this.track,
    required this.colors,
  });

  final PreviewLevels shares;
  final bool rtl;
  final Color track;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final bar = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(bar, Paint()..color = track);
    canvas.save();
    canvas.clipRRect(bar);
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    const gap = 2.0;
    var left = 0.0;
    for (final (index, share) in shares.values.indexed) {
      final width = size.width * share.clamp(0.0, 1.0);
      if (width < 0.5) continue;
      canvas.drawRect(
        Rect.fromLTWH(left, 0, width, size.height),
        Paint()..color = colors[index],
      );
      left += width;
      // A seam keeps neighbours apart.
      canvas.drawRect(
        Rect.fromLTWH(left, 0, math.min(gap, size.width - left), size.height),
        Paint()..color = track,
      );
      left += gap;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShareBarPainter old) =>
      old.shares != shares ||
      old.rtl != rtl ||
      old.track != track ||
      old.colors.length != colors.length ||
      old.colors.indexed.any((entry) => entry.$2 != colors[entry.$1]);
}
