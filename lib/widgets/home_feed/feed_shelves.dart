import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/home_feed/feed_art.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_plan.dart';
import 'package:mornye/widgets/home_feed/feed_songs.dart' show feedTypeLabel;
import 'package:mornye/widgets/home_feed/feed_tone.dart';

double _scaled(BuildContext context, double size) =>
    MediaQuery.textScalerOf(context).scale(size);

/// A shelf ends as far from the page as it starts; each entry already has
/// [gap] behind it.
EdgeInsetsGeometry _shelfPadding(double edge, double gap) =>
    EdgeInsetsDirectional.only(start: edge, end: math.max(0, edge - gap));

/// An entry that opens a page: it gives under a press, and a hold or a right
/// click opens its menu.
class FeedTile extends StatelessWidget {
  const FeedTile({
    super.key,
    required this.host,
    required this.item,
    required this.coverSide,
    required this.child,
    this.radius = 16,
  });

  final FeedHost host;
  final ExploreItem item;

  /// How large its cover is, for the page it opens.
  final double coverSide;

  /// Of the mark a pointer or the keyboard leaves on it.
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: context.l10n.a11yOpenItem(
      feedTypeLabel(context, item.type),
      item.name,
    ),
    excludeSemantics: true,
    onTap: () => host.open(context, item, coverSide: coverSide),
    onLongPress: () => host.menu(context, item),
    child: DesktopContextMenuRegion(
      onContextMenu: (position) => host.menu(context, item, position: position),
      child: ExpressivePressable.builder(
        builder: (context, onPress) => Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              child,
              Positioned.fill(
                child: InkWell(
                  borderRadius: BorderRadius.circular(radius),
                  onHighlightChanged: onPress,
                  onTap: () => host.open(context, item, coverSide: coverSide),
                  onLongPress: () => host.menu(context, item),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The two lines under a cover.
class FeedCaption extends StatelessWidget {
  const FeedCaption({
    super.key,
    required this.item,
    this.large = false,
    this.centered = false,
  });

  final ExploreItem item;
  final bool large;
  final bool centered;

  /// How tall the two lines are.
  static double heightOf(BuildContext context, {bool large = false}) =>
      _scaled(context, large ? 40 : 33) + 8;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final align = centered ? TextAlign.center : TextAlign.start;
    final second = item.artists.isNotEmpty || item.type == 'artist'
        ? item.artists
        : item.description ?? '';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: (large ? text.bodyLarge : text.bodyMedium)!.copyWith(
              height: 1.24,
              fontWeight: large ? FontWeight.w700 : FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
          if (second.isNotEmpty)
            Text(
              second,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: (large ? text.bodyMedium : text.bodySmall)!.copyWith(
                height: 1.24,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// A person in a shape. In a row the shape turns as the row moves.
class FeedPortrait extends StatelessWidget {
  const FeedPortrait({
    super.key,
    required this.host,
    required this.section,
    required this.item,
    required this.index,
    required this.side,
    this.moves,
    this.large = false,
  });

  final FeedHost host;
  final ExploreSection section;
  final ExploreItem item;
  final int index;
  final double side;
  final ScrollController? moves;

  /// With a larger name, between small ones.
  final bool large;

  static double heightOf(BuildContext context, double side) =>
      side + _scaled(context, 20) + 10;

  @override
  Widget build(BuildContext context) {
    final moves = MediaQuery.disableAnimationsOf(context) ? null : this.moves;
    final shape = feedPortraits[index % feedPortraits.length];
    return FeedTile(
      host: host,
      item: item,
      coverSide: side,
      radius: side / 3,
      child: SizedBox(
        width: side,
        child: Column(
          children: [
            FeedTravel(
              section: section,
              item: item,
              corners: null,
              child: ClipPath(
                clipper: FeedPortraitClipper(
                  shape,
                  moves: moves,
                  angle: () =>
                      index * 0.7 +
                      (moves != null && moves.hasClients
                          ? moves.offset * 0.0042
                          : 0),
                ),
                child: FeedArt(item: item, width: side),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                fontSize: large ? 20 : null,
                height: 1.24,
                fontWeight: large ? FontWeight.w700 : FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FeedArtists extends StatelessWidget {
  const FeedArtists({
    super.key,
    required this.block,
    required this.host,
    required this.edge,
  });

  final FeedBlock block;
  final FeedHost host;
  final double edge;

  static double sideFor(double width) => width >= 900
      ? 160
      : width >= 640
      ? 146
      : 124;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 18.0;
      final side = sideFor(constraints.maxWidth);
      return SizedBox(
        height: FeedPortrait.heightOf(context, side),
        child: DesktopScrollArrows(
          centerAt: side / 2,
          builder: (context, controller) => ListView.builder(
            controller: controller,
            scrollDirection: Axis.horizontal,
            padding: _shelfPadding(edge, gap),
            itemExtent: side + gap,
            itemCount: block.items.length,
            itemBuilder: (context, index) => Align(
              alignment: AlignmentDirectional.topStart,
              child: FeedPortrait(
                host: host,
                section: block.section,
                item: block.items[index],
                index: index,
                side: side,
                moves: controller,
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// A cover with its two lines.
class FeedRecord extends StatelessWidget {
  const FeedRecord({
    super.key,
    required this.host,
    required this.section,
    required this.item,
    required this.side,
    this.radius = 16,
    this.large = false,
  });

  final FeedHost host;
  final ExploreSection section;
  final ExploreItem item;
  final double side;
  final double radius;
  final bool large;

  @override
  Widget build(BuildContext context) => FeedTile(
    host: host,
    item: item,
    coverSide: side,
    radius: radius,
    child: SizedBox(
      width: side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FeedCover(section: section, item: item, side: side, radius: radius),
          FeedCaption(item: item, large: large),
        ],
      ),
    ),
  );
}

/// Records on a wall that goes on sideways: one large, then four small.
class FeedRecords extends StatelessWidget {
  const FeedRecords({
    super.key,
    required this.block,
    required this.host,
    required this.edge,
  });

  final FeedBlock block;
  final FeedHost host;
  final double edge;

  static const _gap = 14.0;
  static const _together = 5;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 640;
      final small = wide ? 124.0 : 94.0;
      final caption = FeedCaption.heightOf(context);
      const between = 10.0;
      final height = (small + caption) * 2 + between;
      // The large one ends with the small ones beside it.
      final large = height - FeedCaption.heightOf(context, large: true);
      final items = block.items;
      final groups = (items.length / _together).ceil();
      return SizedBox(
        height: height,
        child: DesktopScrollArrows(
          centerAt: large / 2,
          builder: (context, controller) => ListView.builder(
            controller: controller,
            scrollDirection: Axis.horizontal,
            padding: _shelfPadding(edge, _gap),
            itemCount: groups,
            itemBuilder: (context, group) {
              final start = group * _together;
              final rest = items.sublist(
                start + 1,
                math.min(items.length, start + _together),
              );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FeedRecord(
                    host: host,
                    section: block.section,
                    item: items[start],
                    side: large,
                    radius: 28,
                    large: true,
                  ),
                  const SizedBox(width: _gap),
                  for (var i = 0; i < rest.length; i += 2) ...[
                    Column(
                      spacing: between,
                      children: [
                        for (final item in rest.skip(i).take(2))
                          SizedBox(
                            height: small + caption,
                            child: FeedRecord(
                              host: host,
                              section: block.section,
                              item: item,
                              side: small,
                              radius: wide ? 20 : 18,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: _gap),
                  ],
                ],
              );
            },
          ),
        ),
      );
    },
  );
}

/// A playlist as a poster: its picture, and its own colour under what it says
/// of itself.
class FeedPoster extends StatelessWidget {
  const FeedPoster({
    super.key,
    required this.host,
    required this.section,
    required this.item,
    required this.width,
    this.turned = false,
  });

  final FeedHost host;
  final ExploreSection section;
  final ExploreItem item;
  final double width;

  /// With the picture before the words rather than after them.
  final bool turned;

  static double heightOf(BuildContext context, {required bool wide}) =>
      (wide ? 192 : 168) + math.max(0, _scaled(context, 72) - 72);

  static double widthFor(double page) =>
      page >= 640 ? 372 : math.min(312, page - 72);

  @override
  Widget build(BuildContext context) => FeedTile(
    host: host,
    item: item,
    coverSide: width / 2,
    radius: 28,
    child: FeedTravel(
      section: section,
      item: item,
      corners: BorderRadius.circular(28),
      child: FeedToneBuilder(
        item: item,
        builder: (context, tone) => LayoutBuilder(
          builder: (context, box) {
            final height = box.maxHeight;
            final side = math.min(height, width * 0.52);
            final text = Theme.of(context).textTheme;
            final says = (item.description?.trim().isNotEmpty ?? false)
                ? item.description!.trim()
                : item.artists;
            return ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: ColoredBox(
                color: tone.fill,
                child: SizedBox(
                  width: width,
                  height: height,
                  child: Stack(
                    children: [
                      PositionedDirectional(
                        start: turned ? 0 : null,
                        end: turned ? null : 0,
                        top: 0,
                        child: FeedArt(
                          item: item,
                          width: side,
                          height: height,
                          fill: tone.fill,
                        ),
                      ),
                      PositionedDirectional(
                        start: turned ? side * 0.76 : null,
                        end: turned ? null : side * 0.76,
                        top: 0,
                        bottom: 0,
                        width: side * 0.24 + 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: feedFade(
                              tone.fill,
                              begin: turned
                                  ? AlignmentDirectional.centerStart
                                  : AlignmentDirectional.centerEnd,
                              end: turned
                                  ? AlignmentDirectional.centerEnd
                                  : AlignmentDirectional.centerStart,
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          turned ? side + 8 : 20,
                          16,
                          turned ? 18 : side + 4,
                          17,
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: text.titleMedium!.copyWith(
                                  fontSize: 18,
                                  height: 1.16,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  color: tone.ink,
                                ),
                              ),
                              if (says.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Flexible(
                                  child: Text(
                                    says,
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.bodySmall!.copyWith(
                                      fontSize: 13,
                                      height: 1.3,
                                      fontWeight: FontWeight.w500,
                                      color: tone.quiet,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

class FeedLists extends StatelessWidget {
  const FeedLists({
    super.key,
    required this.block,
    required this.host,
    required this.edge,
  });

  final FeedBlock block;
  final FeedHost host;
  final double edge;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 8.0;
      final page = constraints.maxWidth;
      final width = FeedPoster.widthFor(page);
      return SizedBox(
        height: FeedPoster.heightOf(context, wide: page >= 640),
        child: DesktopScrollArrows(
          builder: (context, controller) => ListView.builder(
            controller: controller,
            scrollDirection: Axis.horizontal,
            padding: _shelfPadding(edge, gap),
            itemExtent: width + gap,
            itemCount: block.items.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsetsDirectional.only(end: gap),
              child: FeedPoster(
                host: host,
                section: block.section,
                item: block.items[index],
                width: width,
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// One row of covers of any kind.
class FeedCovers extends StatelessWidget {
  const FeedCovers({
    super.key,
    required this.block,
    required this.host,
    required this.edge,
  });

  final FeedBlock block;
  final FeedHost host;
  final double edge;

  static double sideFor(double page) => page >= 640 ? 172 : 148;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 12.0;
      final side = sideFor(constraints.maxWidth);
      return SizedBox(
        height: side + FeedCaption.heightOf(context),
        child: DesktopScrollArrows(
          centerAt: side / 2,
          builder: (context, controller) => ListView.builder(
            controller: controller,
            scrollDirection: Axis.horizontal,
            padding: _shelfPadding(edge, gap),
            itemExtent: side + gap,
            itemCount: block.items.length,
            itemBuilder: (context, index) {
              final item = block.items[index];
              return Align(
                alignment: AlignmentDirectional.topStart,
                child: item.type == 'artist'
                    ? FeedPortrait(
                        host: host,
                        section: block.section,
                        item: item,
                        index: index,
                        side: side,
                        moves: controller,
                      )
                    : FeedRecord(
                        host: host,
                        section: block.section,
                        item: item,
                        side: side,
                        radius: 20,
                      ),
              );
            },
          ),
        ),
      );
    },
  );
}
