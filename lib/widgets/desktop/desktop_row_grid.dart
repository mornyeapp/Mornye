import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/audio_quality_badges.dart'
    show ExplicitTrackTitle;
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';

/// Rows in three lines that scroll sideways, as the reference app sets its
/// episode lists on a desktop: columns 374pt apart, rows 118pt. A null
/// [itemCount] draws the cells loading.
class DesktopRowGrid extends StatelessWidget {
  const DesktopRowGrid({
    super.key,
    required this.storageId,
    required this.itemCount,
    required this.itemBuilder,
    required this.inset,
  });

  static const rows = 3;
  static const art = 102.0;
  static const _rowGap = 16.0;
  static const _width = 348.0;
  static const _columnGap = 26.0;

  /// Names the grid's saved scroll offset, apart from the page's own.
  final String storageId;
  final int? itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final count = itemCount;
    const height = rows * art + (rows - 1) * _rowGap;
    Widget column(int start, Widget Function(int index) cell) => SizedBox(
      width: _width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var row = 0; row < rows; row++) ...[
            if (row > 0) const SizedBox(height: _rowGap),
            if (count == null || start + row < count) cell(start + row),
          ],
        ],
      ),
    );
    if (count == null) {
      return SizedBox(
        height: height,
        child: ShimmerLoading(
          child: ListView.separated(
            physics: const NeverScrollableScrollPhysics(),
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: inset),
            itemCount: 4,
            separatorBuilder: (_, _) => const SizedBox(width: _columnGap),
            itemBuilder: (context, index) =>
                column(index * rows, (_) => const _CellSkeleton()),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: DesktopScrollArrows(
        builder: (context, controller) => ListView.separated(
          key: PageStorageKey('row-grid:$storageId'),
          controller: controller,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: inset),
          itemCount: (count / rows).ceil(),
          separatorBuilder: (_, _) => const SizedBox(width: _columnGap),
          itemBuilder: (context, index) => column(
            index * rows,
            (at) => Builder(builder: (context) => itemBuilder(context, at)),
          ),
        ),
      ),
    );
  }
}

/// One cell of a [DesktopRowGrid]: art with 6pt corners, a 10pt capital
/// caption over an 11pt title and two 10pt lines of details, and a More
/// button. A click runs [onTap]; a right press, a long press and More open
/// the item's menu at a global position. The cell does not light under the
/// pointer, as the reference app's do not.
class DesktopRowGridCell extends StatelessWidget {
  const DesktopRowGridCell({
    super.key,
    required this.art,
    required this.title,
    required this.onTap,
    required this.onMenu,
    this.caption = '',
    this.details = '',
    this.explicit = false,
    this.below,
    this.current = false,
    this.playing = false,
  });

  /// Drawn at [DesktopRowGrid.art] square; the cell rounds its corners.
  final Widget art;
  final String caption;
  final String title;
  final String details;

  /// Ends the title with the explicit mark.
  final bool explicit;

  /// Under the details, such as a progress line.
  final Widget? below;

  /// Marks the item on air: the title in the accent and the playing mark.
  final bool current;
  final bool playing;
  final VoidCallback onTap;
  final ValueChanged<Offset> onMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final family = theme.textTheme.bodyMedium?.fontFamily;
    final below = this.below;
    return Semantics(
      button: true,
      selected: current,
      label: [
        title,
        if (explicit) context.l10n.metadataExplicitValue,
        caption,
        details,
      ].where((s) => s.isNotEmpty).join(', '),
      child: DesktopContextMenuRegion(
        onContextMenu: onMenu,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onLongPress: () =>
              onMenu(contextMenuOriginOf(context) ?? Offset.zero),
          child: SizedBox(
            height: DesktopRowGrid.art,
            child: Row(
              children: [
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox.square(
                        dimension: DesktopRowGrid.art,
                        child: art,
                      ),
                    ),
                    if (current)
                      PositionedDirectional(
                        start: 6,
                        bottom: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.surface.withValues(alpha: 0.9),
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: NowPlayingIndicator(
                              playing: playing,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (caption.isNotEmpty)
                        Text(
                          caption.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: family,
                            fontSize: 10,
                            height: 1.2,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      // Text snaps to whole points in its line; the padding
                      // sets the title's baseline half a point lower.
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 0.5),
                        child: ExplicitTrackTitle(
                          title: title,
                          explicit: explicit,
                          badge: const _ExplicitMark(),
                          badgeGap: 4.5,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: family,
                            fontSize: 11,
                            height: 17 / 11,
                            color: current ? colors.primary : colors.onSurface,
                          ),
                        ),
                      ),
                      if (details.isNotEmpty)
                        Text(
                          details,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: family,
                            fontSize: 10,
                            height: 1.3,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      if (below != null) ...[const SizedBox(height: 6), below],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Builder(
                  builder: (button) => CompactMenuPress(
                    onOpen: () => onMenu(
                      contextMenuPositionBelow(button) ??
                          contextMenuOriginOf(button) ??
                          Offset.zero,
                    ),
                    builder: (context, onPressed) => SizedBox.square(
                      dimension: 28,
                      child: IconButton(
                        onPressed: onPressed,
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).showMenuTooltip,
                        padding: EdgeInsets.zero,
                        iconSize: 14.5,
                        style: const ButtonStyle(
                          splashFactory: NoSplash.splashFactory,
                          overlayColor: WidgetStatePropertyAll(
                            Colors.transparent,
                          ),
                        ),
                        icon: Icon(
                          CupertinoIcons.ellipsis,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The explicit mark of the reference app's episode grid: a 7.8pt square in
/// the details' tone with the letter cut out of it.
class _ExplicitMark extends StatelessWidget {
  const _ExplicitMark();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: context.l10n.metadataExplicitValue,
      excludeFromSemantics: true,
      // Centered on the line, the padding drops the square to the baseline.
      child: Padding(
        padding: const EdgeInsets.only(top: 0.8),
        child: CustomPaint(
          key: const ValueKey('row-grid-explicit'),
          size: const Size.square(7.8),
          painter: _ExplicitMarkPainter(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
            family: theme.textTheme.bodyMedium?.fontFamily,
          ),
        ),
      ),
    );
  }
}

class _ExplicitMarkPainter extends CustomPainter {
  const _ExplicitMarkPainter({required this.color, required this.family});

  final Color color;
  final String? family;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.saveLayer(bounds, Paint());
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(1.5)),
      Paint()..color = color,
    );
    final letter = TextPainter(
      text: TextSpan(
        text: 'E',
        style: TextStyle(
          fontFamily: family,
          fontSize: 6,
          height: 1,
          fontWeight: FontWeight.w600,
          foreground: Paint()..blendMode = BlendMode.dstOut,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    letter.paint(
      canvas,
      Offset(
        (size.width - letter.width) / 2,
        (size.height - letter.height) / 2,
      ),
    );
    letter.dispose();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ExplicitMarkPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.family != family;
}

class _CellSkeleton extends StatelessWidget {
  const _CellSkeleton();

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: DesktopRowGrid.art,
    child: Row(
      children: [
        SkeletonBox(
          width: DesktopRowGrid.art,
          height: DesktopRowGrid.art,
          borderRadius: 6,
        ),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBox(width: 80, height: 9, borderRadius: 3),
              SizedBox(height: 6),
              SkeletonBox(width: 150, height: 12, borderRadius: 4),
              SizedBox(height: 6),
              SkeletonBox(width: 190, height: 10, borderRadius: 4),
            ],
          ),
        ),
      ],
    ),
  );
}
