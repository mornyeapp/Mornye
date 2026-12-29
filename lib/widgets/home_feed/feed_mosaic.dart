import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/home_feed/feed_art.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_shelves.dart';
import 'package:mornye/widgets/home_feed/feed_tone.dart';

/// One band of a mosaic: a row of small tiles, or two rows around a large one.
@immutable
class MosaicBand {
  const MosaicBand(this.start, this.count, {this.large});

  final int start;
  final int count;

  /// The column the large tile starts in; null in a plain row.
  final int? large;

  /// Lays [count] tiles out in [columns], the large ones on changing sides.
  static List<MosaicBand> layOut(int count, int columns) {
    final full = 1 + (columns - 2) * 2;
    final places = columns < 6
        ? [0, columns - 2]
        : [0, columns - 2, (columns - 2) ~/ 2];
    final bands = <MosaicBand>[];
    var start = 0, turn = 0;
    var plain = false;
    while (start < count) {
      final rest = count - start;
      // The first one is large even where the rest leaves a gap under it.
      if (!plain && (rest >= full || start == 0 && rest >= columns)) {
        final taken = math.min(rest, full);
        final place = places[turn++ % places.length];
        bands.add(MosaicBand(start, taken, large: place));
        start += taken;
        // Few columns need a quiet row between two large tiles.
        plain = columns < 6;
      } else {
        final taken = math.min(rest, columns);
        bands.add(MosaicBand(start, taken));
        start += taken;
        plain = false;
      }
    }
    return bands;
  }

  @override
  bool operator ==(Object other) =>
      other is MosaicBand &&
      other.start == start &&
      other.count == count &&
      other.large == large;

  @override
  int get hashCode => Object.hash(start, count, large);

  @override
  String toString() => 'MosaicBand($start, $count, large: $large)';
}

/// The entries of a section as a mosaic: now and then one of them is large, in
/// its own colour, between small ones.
class FeedMosaic extends StatelessWidget {
  const FeedMosaic({
    super.key,
    required this.items,
    required this.tags,
    required this.host,
    required this.width,
    this.arriving,
  });

  final List<ExploreItem> items;

  /// The section the covers came from.
  final ExploreSection tags;
  final FeedHost host;

  /// Of the mosaic, without the space beside it.
  final double width;

  /// Whether the tiles that are built now have just been chosen.
  final ValueGetter<bool>? arriving;

  static const _least = 148.0;

  @override
  Widget build(BuildContext context) {
    final wide = width >= 560;
    final gap = wide ? 14.0 : 10.0;
    final columns = wide ? math.max(4, (width + gap) ~/ (_least + gap)) : 3;
    final side = (width - gap * (columns - 1)) / columns;
    final cell = side + FeedCaption.heightOf(context);
    final between = wide ? 16.0 : 12.0;
    final bands = MosaicBand.layOut(items.length, columns);
    double heightOf(MosaicBand band) =>
        (band.large == null ? cell : cell * 2 + between) + between;
    return SliverVariedExtentList.builder(
      itemCount: bands.length,
      itemExtentBuilder: (index, _) =>
          index < bands.length ? heightOf(bands[index]) : null,
      itemBuilder: (context, index) => _Band(
        mosaic: this,
        band: bands[index],
        columns: columns,
        side: side,
        cell: cell,
        gap: gap,
        between: between,
      ),
    );
  }
}

class _Band extends StatelessWidget {
  const _Band({
    required this.mosaic,
    required this.band,
    required this.columns,
    required this.side,
    required this.cell,
    required this.gap,
    required this.between,
  });

  final FeedMosaic mosaic;
  final MosaicBand band;
  final int columns;
  final double side;
  final double cell;
  final double gap;
  final double between;

  @override
  Widget build(BuildContext context) {
    final large = band.large;
    final rows = large == null ? 1 : 2;
    final free = [
      for (var row = 0; row < rows; row++)
        for (var column = 0; column < columns; column++)
          if (large == null || column < large || column > large + 1)
            (column, row),
    ];
    Widget at(int column, int row, Widget child) => PositionedDirectional(
      start: column * (side + gap),
      top: row * (cell + between),
      child: child,
    );
    final first = large == null ? 0 : 1;
    return Stack(
      children: [
        if (large != null)
          at(
            large,
            0,
            _arrive(
              band.start,
              _LargeTile(
                host: mosaic.host,
                section: mosaic.tags,
                item: mosaic.items[band.start],
                index: band.start,
                width: side * 2 + gap,
                height: cell * 2 + between,
              ),
            ),
          ),
        for (var i = first; i < band.count; i++)
          at(
            free[i - first].$1,
            free[i - first].$2,
            _arrive(band.start + i, _small(band.start + i)),
          ),
      ],
    );
  }

  Widget _small(int index) {
    final item = mosaic.items[index];
    return item.type == 'artist'
        ? FeedPortrait(
            host: mosaic.host,
            section: mosaic.tags,
            item: item,
            index: index,
            side: side,
          )
        : FeedRecord(
            host: mosaic.host,
            section: mosaic.tags,
            item: item,
            side: side,
            radius: side >= 140 ? 20 : 18,
          );
  }

  Widget _arrive(int index, Widget child) => FeedArrival(
    key: ValueKey((mosaic.items[index].type, mosaic.items[index].id)),
    index: index,
    arriving: mosaic.arriving,
    child: child,
  );
}

/// Lets a tile that has just been chosen grow into its place, one after the
/// other. One that scrolls into sight is simply there.
class FeedArrival extends StatefulWidget {
  const FeedArrival({
    super.key,
    required this.index,
    required this.arriving,
    required this.child,
  });

  final int index;
  final ValueGetter<bool>? arriving;
  final Widget child;

  @override
  State<FeedArrival> createState() => _FeedArrivalState();
}

class _FeedArrivalState extends State<FeedArrival> {
  bool _arrives = false;
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    _arrives =
        (widget.arriving?.call() ?? false) &&
        !MediaQuery.disableAnimationsOf(context);
  }

  @override
  Widget build(BuildContext context) {
    if (!_arrives) return widget.child;
    final wait = math.min(widget.index, 14) * 24;
    final total = 340 + wait;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MotionPace.duration(Duration(milliseconds: total)),
      curve: Interval(wait / total, 1, curve: Curves.easeOutCubic),
      child: widget.child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.scale(scale: 0.86 + 0.14 * value, child: child),
      ),
    );
  }
}

/// The large tile of a band: a picture that runs into its own colour, with
/// its words on that colour. A person stands in a shape, as the small ones.
class _LargeTile extends StatelessWidget {
  const _LargeTile({
    required this.host,
    required this.section,
    required this.item,
    required this.index,
    required this.width,
    required this.height,
  });

  final FeedHost host;
  final ExploreSection section;
  final ExploreItem item;
  final int index;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (item.type == 'artist') {
      return SizedBox(
        height: height,
        child: Center(
          child: FeedPortrait(
            host: host,
            section: section,
            item: item,
            index: index,
            side: width,
            large: true,
          ),
        ),
      );
    }
    final radius = width >= 280 ? 32.0 : 28.0;
    return FeedTile(
      host: host,
      item: item,
      coverSide: width,
      radius: radius,
      child: FeedTravel(
        section: section,
        item: item,
        corners: BorderRadius.circular(radius),
        child: FeedToneBuilder(
          item: item,
          builder: (context, tone) => ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: ColoredBox(
              color: tone.fill,
              child: SizedBox(
                width: width,
                height: height,
                child: Stack(
                  children: [
                    FeedArt(item: item, width: width, fill: tone.fill),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: width * 0.62,
                      height: width * 0.38 + 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: feedFade(
                            tone.fill,
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                      ),
                    ),
                    _words(context, tone),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(BuildContext context, FeedTone tone) {
    final text = Theme.of(context).textTheme;
    final description = item.description?.trim() ?? '';
    final says = item.artists.isNotEmpty ? item.artists : description;
    final roomy = width >= 280;
    return Positioned(
      left: roomy ? 20 : 17,
      right: roomy ? 20 : 17,
      bottom: roomy ? 18 : 15,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            item.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text.titleLarge!.copyWith(
              fontSize: roomy ? 22 : 19,
              height: 1.14,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: tone.ink,
            ),
          ),
          if (says.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              says,
              maxLines: item.artists.isEmpty ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium!.copyWith(
                fontSize: 13.5,
                height: 1.28,
                fontWeight: FontWeight.w500,
                color: tone.quiet,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
