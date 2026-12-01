import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// The Library's desktop album grid, as the reference app sets a page of
/// covers: about 200 pt covers 20 pt apart (209 at a 1400 pt window).
abstract final class DesktopAlbumGrid {
  /// The grid's side margin.
  static const double edge = 33.5;
  static const double spacing = 20;
  static const double rowGap = 16;
  static const double radius = 8;

  /// Columns that fit [extent] at about 201 pt each.
  static int columns(double extent) =>
      ((extent + spacing) / 221).floor().clamp(2, 12);

  /// The caption's room under a cover: two title lines and the artist's.
  static double textHeight(TextScaler scaler) => scaler.scale(16) * 3 + 9;

  static SliverGridDelegate delegate(BuildContext context, double extent) {
    final count = columns(extent);
    final width = (extent - spacing * (count - 1)) / count;
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: count,
      crossAxisSpacing: spacing,
      mainAxisSpacing: rowGap,
      mainAxisExtent: width + textHeight(MediaQuery.textScalerOf(context)),
    );
  }
}

/// [itemCount] tiles in [DesktopAlbumGrid]'s columns.
class SliverDesktopAlbumGrid extends StatelessWidget {
  const SliverDesktopAlbumGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => SliverLayoutInfoBuilder(
    select: (constraints) => constraints.crossAxisExtent,
    builder: (context, extent) => SliverGrid.builder(
      gridDelegate: DesktopAlbumGrid.delegate(context, extent),
      itemCount: itemCount,
      itemBuilder: itemBuilder,
    ),
  );
}

/// One album of [DesktopAlbumGrid]: the cover, its title on up to two 13 pt
/// lines and the artist in gray under it.
class DesktopAlbumTile extends StatelessWidget {
  const DesktopAlbumTile({
    super.key,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onLongPressUp,
    this.selected = false,
    this.badge,
  });

  final Widget cover;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onLongPressUp;

  /// Rings the cover in the accent color.
  final bool selected;

  /// Sits in the cover's bottom end corner.
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // Dark grids set the title in full white over a brighter artist than
    // the system labels; #a9a9a9 renders at the reference's #b8b8b8.
    final dark = colors.brightness == Brightness.dark;
    final badge = this.badge;
    return Semantics(
      button: true,
      selected: selected,
      child: TvTapTarget(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPressUp: onLongPressUp,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      DesktopAlbumGrid.radius,
                    ),
                    child: cover,
                  ),
                  if (selected)
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: colors.primary, width: 4),
                          borderRadius: BorderRadius.circular(
                            DesktopAlbumGrid.radius,
                          ),
                        ),
                      ),
                    ),
                  if (badge != null)
                    PositionedDirectional(end: 8, bottom: 8, child: badge),
                ],
              ),
            ),
            // Measured: 13pt lines 16pt apart, capitals 8.5pt under the cover.
            const SizedBox(height: 5),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 16 / 13,
                fontWeight: FontWeight.w500,
                color: dark ? Colors.white : null,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 16 / 13,
                color: dark ? const Color(0xffa9a9a9) : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
