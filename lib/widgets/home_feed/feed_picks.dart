import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_plan.dart';
import 'package:mornye/widgets/home_feed/feed_snap.dart';
import 'package:mornye/widgets/home_feed/feed_songs.dart';

const double _rowGap = 2;
const double _columnGap = 12;
const _outer = Radius.circular(20);
const _inner = Radius.circular(4);

/// How songs stand in columns, with a large one in each or in rows only.
@immutable
class PicksLayout {
  const PicksLayout._({
    required this.sizes,
    required this.shown,
    required this.column,
    required this.lead,
    required this.row,
  });

  /// For a space this [width], rows this tall. Larger text needs [more] room
  /// on the large songs.
  factory PicksLayout.of({
    required int count,
    required double width,
    required double row,
    double more = 0,
    bool large = true,
  }) {
    const most = 4;
    final fits = width >= 1040
        ? 3
        : width >= 640
        ? 2
        : 1;
    // Few songs still fill the space.
    final columns = math.max((count / most).ceil(), math.min(fits, count));
    final shown = math.min(fits, columns);
    // The next column shows at the edge.
    final rest = columns > shown ? (shown == 1 ? 22 : 34) : 0;
    final column = (width - _columnGap * (shown - 1) - rest) / shown;
    final sizes = [
      for (var i = 0; i < columns; i++)
        count ~/ columns + (i < count % columns ? 1 : 0),
    ];
    final alone = sizes.first == 1;
    final lead = alone
        ? (column * 0.6).clamp(170.0, 260.0)
        : shown == 1
        ? (column * 0.48).clamp(150.0, 190.0)
        : (column * 0.46).clamp(164.0, 210.0);
    return PicksLayout._(
      sizes: sizes,
      shown: shown,
      column: column,
      lead: large ? lead + more : row,
      row: row,
    );
  }

  /// How many songs each column has. The first ones have one more where they
  /// do not come out even.
  final List<int> sizes;

  /// How many columns are in sight at once.
  final int shown;
  final double column;

  /// The first song of the longest column. A large one in a shorter column is
  /// as much taller as that has fewer rows.
  final double lead;
  final double row;

  double get height => lead + (sizes.first - 1) * (row + _rowGap);

  double leadIn(int column) => height - (sizes[column] - 1) * (row + _rowGap);

  int startOf(int column) => sizes.take(column).fold(0, (sum, n) => sum + n);
}

/// Songs chosen for one person, in columns that each may have a large one.
/// Beside each other they have it on top and at the foot in turn.
class FeedPicks extends StatelessWidget {
  const FeedPicks({
    super.key,
    required this.block,
    required this.host,
    required this.padding,
    this.large = true,
  });

  final FeedBlock block;
  final FeedHost host;

  /// Space beside the page's content.
  final EdgeInsetsDirectional padding;

  /// Off where the page has its large picture already.
  final bool large;

  static PicksLayout layoutOf(
    BuildContext context, {
    required int count,
    required double width,
    bool large = true,
  }) => PicksLayout.of(
    count: count,
    width: width,
    row: feedSongHeight(context),
    more: math.max(0, (MediaQuery.textScalerOf(context).scale(40) - 40) * 2),
    large: large,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (block.items.isEmpty) return const SizedBox.shrink();
      final layout = layoutOf(
        context,
        count: block.items.length,
        width: constraints.maxWidth - padding.horizontal,
        large: large,
      );
      final step = layout.column + _columnGap;
      Widget list(ScrollController? controller) => ListView.builder(
        controller: controller,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsetsDirectional.only(
          start: padding.start,
          end: math.max(0, padding.end - _columnGap),
        ),
        physics: isDesktopPlatform ? null : FeedSnapPhysics(extent: step),
        itemExtent: step,
        itemCount: layout.sizes.length,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsetsDirectional.only(end: _columnGap),
          child: _column(layout, index),
        ),
      );
      return SizedBox(
        height: layout.height,
        child: layout.shown == 1
            ? list(null)
            : DesktopScrollArrows(
                pageOf: (_) => step * layout.shown,
                builder: (context, controller) => list(controller),
              ),
      );
    },
  );

  Widget _column(PicksLayout layout, int index) {
    final songs = block.items;
    final start = layout.startOf(index);
    final first = large ? 1 : 0;
    final rows = layout.sizes[index] - first;
    final foot = large && layout.shown > 1 && index.isOdd && rows > 0;
    Widget lead() => SizedBox(
      height: layout.leadIn(index),
      child: FeedLeadSong(
        host: host,
        section: block.section,
        song: songs[start],
        among: songs,
        place: null,
        flat: layout.leadIn(index) <= layout.column * 0.58,
        corners: BorderRadius.vertical(
          top: foot ? _inner : _outer,
          bottom: foot || rows == 0 ? _outer : _inner,
        ),
      ),
    );
    return Column(
      spacing: _rowGap,
      children: [
        if (large && !foot) lead(),
        for (var i = 0; i < rows; i++)
          SizedBox(
            height: layout.row,
            child: FeedSongRow(
              key: ValueKey(songs[start + first + i].id),
              host: host,
              section: block.section,
              song: songs[start + first + i],
              among: songs,
              first: false,
              last: false,
              corners: BorderRadius.vertical(
                top: i == 0 && (foot || !large) ? _outer : _inner,
                bottom: i == rows - 1 && !foot ? _outer : _inner,
              ),
            ),
          ),
        if (foot) lead(),
      ],
    );
  }
}

/// Stands where [FeedPicks] will while its songs are asked for.
class FeedPicksSkeleton extends StatelessWidget {
  const FeedPicksSkeleton({super.key, required this.padding});

  final EdgeInsetsDirectional padding;

  static const _expected = 12;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final layout = FeedPicks.layoutOf(
        context,
        count: _expected,
        width: constraints.maxWidth - padding.horizontal,
      );
      Widget box(double height) =>
          SkeletonBox(width: layout.column, height: height, borderRadius: 12);
      return ExcludeSemantics(
        child: ShimmerLoading(
          child: SizedBox(
            height: layout.height,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: padding,
              itemCount: layout.sizes.length,
              separatorBuilder: (_, _) => const SizedBox(width: _columnGap),
              itemBuilder: (_, index) {
                final foot = layout.shown > 1 && index.isOdd;
                return Column(
                  spacing: _rowGap,
                  children: [
                    if (!foot) box(layout.lead),
                    for (var i = 1; i < layout.sizes[index]; i++)
                      box(layout.row),
                    if (foot) box(layout.lead),
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );
}
