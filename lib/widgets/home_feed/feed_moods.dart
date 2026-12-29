import 'package:material_color_utilities/hct/hct.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/home_feed/feed_art.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_plan.dart';

/// The colour of [mood]: the one its service gives it, else the next hue
/// around the wheel for its place.
Color feedMoodColor(ExploreItem mood, int index) =>
    Color(mood.color ?? Hct.from((index * 137.5) % 360, 44, 60).toInt());

/// The shape of a mood in its colour, [lighter] or darker by some tones.
Color feedMoodShade(Color mood, Brightness brightness, [double lighter = 0]) {
  final dark = brightness == Brightness.dark;
  return Color(
    Hct.from(
      Hct.fromInt(mood.toARGB32()).hue,
      dark ? 52 : 44,
      (dark ? 47 : 73) + lighter,
    ).toInt(),
  );
}

/// Moods and genres, each in the colour its service gives it, joined into one
/// block of tiles.
class FeedMoods extends StatelessWidget {
  const FeedMoods({
    super.key,
    required this.block,
    required this.host,
    required this.edge,
    this.whole = false,
  });

  final FeedBlock block;
  final FeedHost host;
  final double edge;

  /// Every mood, rather than the first of them and a tile for the rest.
  final bool whole;

  static const _gap = 3.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth - edge * 2;
      final (columns, most) = width >= 1100
          ? (6, 2)
          : width >= 820
          ? (5, 2)
          : width >= 560
          ? (4, 3)
          : (2, 4);
      final height =
          (width >= 560 ? 70.0 : 62.0) +
          (whole ? 22 : 0) +
          (MediaQuery.textScalerOf(context).scale(17) - 17) * 1.6;
      final moods = block.items;
      final cut = !whole && moods.length > columns * most;
      final count = cut ? columns * most : moods.length;
      BorderRadius corners(int index) =>
          feedBlockCorners(context, index, columns: columns, count: count);
      final tile = (width - _gap * (columns - 1)) / columns;
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: edge),
        child: Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (var i = 0; i < count; i++)
              SizedBox(
                // Rounding must not push the last one to the next row.
                width: tile - 0.01,
                height: height,
                child: cut && i == count - 1
                    ? _AllTile(
                        count: moods.length,
                        corners: corners(i),
                        onTap: () => host.openAll(context, block.section),
                      )
                    : _MoodTile(
                        mood: moods[i],
                        index: i,
                        corners: corners(i),
                        onTap: () => host.openMood(
                          context,
                          moods[i],
                          color: feedMoodColor(moods[i], i),
                        ),
                      ),
              ),
          ],
        ),
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.fill,
    required this.ink,
    required this.corners,
    required this.onTap,
    required this.behind,
  });

  final String label;
  final Color fill;
  final Color ink;
  final BorderRadius corners;
  final VoidCallback onTap;
  final Widget behind;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: ExpressivePressable(
      color: fill,
      shape: RoundedRectangleBorder(borderRadius: corners),
      pressedShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
      ),
      onTap: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          behind,
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 18, end: 52),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium!.copyWith(
                  fontSize: 16.5,
                  height: 1.12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: ink,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _MoodTile extends StatelessWidget {
  const _MoodTile({
    required this.mood,
    required this.index,
    required this.corners,
    required this.onTap,
  });

  final ExploreItem mood;
  final int index;
  final BorderRadius corners;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final color = feedMoodColor(mood, index);
    final hue = Hct.fromInt(color.toARGB32()).hue;
    Color tone(double tone, double chroma) =>
        Color(Hct.from(hue, chroma, tone).toInt());
    return _Tile(
      label: mood.name,
      fill: dark ? tone(27, 34) : tone(88, 24),
      ink: dark ? tone(95, 10) : tone(18, 34),
      corners: corners,
      onTap: onTap,
      behind: CustomPaint(
        painter: _ShapePainter(
          shape: feedPortraits[index % feedPortraits.length],
          turn: index * 0.7,
          color: feedMoodShade(color, brightness),
          mirrored: Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    );
  }
}

class _ShapePainter extends CustomPainter {
  const _ShapePainter({
    required this.shape,
    required this.turn,
    required this.color,
    required this.mirrored,
  });

  final SoftShape shape;
  final double turn;
  final Color color;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    placePath(
      shape.path,
      mirrored ? 18 : size.width - 18,
      size.height - 10,
      // A taller tile has a larger one.
      size.height > 80 ? size.height * 0.6 : 38,
      turn,
    ),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_ShapePainter oldDelegate) =>
      shape != oldDelegate.shape ||
      color != oldDelegate.color ||
      mirrored != oldDelegate.mirrored;
}

/// The way to the moods that have no room on the page.
class _AllTile extends StatelessWidget {
  const _AllTile({
    required this.count,
    required this.corners,
    required this.onTap,
  });

  final int count;
  final BorderRadius corners;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _Tile(
      label: '${context.l10n.searchShowAll} ($count)',
      fill: scheme.primaryContainer,
      ink: scheme.onPrimaryContainer,
      corners: corners,
      onTap: onTap,
      behind: Padding(
        padding: const EdgeInsetsDirectional.only(end: 16),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: AppIcon(
            Icons.arrow_forward_rounded,
            size: 22,
            color: scheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}
