import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/widgets/home_feed/feed_art.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_mosaic.dart';
import 'package:mornye/widgets/home_feed/feed_moods.dart';
import 'package:mornye/widgets/home_feed/feed_plan.dart';
import 'package:mornye/widgets/home_feed/feed_podium.dart';
import 'package:mornye/widgets/home_feed/feed_shelves.dart';
import 'package:mornye/widgets/home_feed/feed_songs.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

/// Every entry of a section: songs as rows, a chart and what was chosen for
/// someone under their first three, playlists that say something of themselves
/// as posters, and everything else as a mosaic.
class FeedWhole extends StatelessWidget {
  const FeedWhole({
    super.key,
    required this.block,
    required this.tags,
    required this.host,
    required this.edge,
    this.ranked = false,
    this.arriving,
  });

  final FeedBlock block;

  /// The section the covers came from.
  final ExploreSection tags;
  final FeedHost host;
  final double edge;

  /// Whether the order of its songs is a chart.
  final bool ranked;

  /// Whether what is built now has just been chosen.
  final ValueGetter<bool>? arriving;

  @override
  Widget build(BuildContext context) => SliverLayoutInfoBuilder<double>(
    select: (constraints) => constraints.crossAxisExtent - edge * 2,
    builder: (context, width) {
      if (block.form == FeedForm.moods) {
        return SliverToBoxAdapter(
          child: FeedMoods(block: block, host: host, edge: edge, whole: true),
        );
      }
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: edge),
        sliver: switch (block.form) {
          FeedForm.songs || FeedForm.picks => _songs(context, width),
          FeedForm.lists when _speak => _posters(context, width),
          _ => FeedMosaic(
            items: block.items,
            tags: tags,
            host: host,
            width: width,
            arriving: arriving,
          ),
        },
      );
    },
  );

  /// Whether most of the playlists have words of their own.
  bool get _speak {
    final said = block.items
        .where((item) => item.description?.trim().isNotEmpty ?? false)
        .length;
    return said * 2 >= block.items.length;
  }

  Widget _posters(BuildContext context, double width) {
    const gap = 8.0;
    final columns = math.max(1, (width + gap) ~/ (320 + gap));
    final side = (width - gap * (columns - 1)) / columns;
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: gap,
        crossAxisSpacing: gap,
        mainAxisExtent: FeedPoster.heightOf(context, wide: width >= 640),
      ),
      itemCount: block.items.length,
      itemBuilder: (context, index) => FeedArrival(
        key: ValueKey(block.items[index].id),
        index: index,
        arriving: arriving,
        child: FeedPoster(
          host: host,
          section: tags,
          item: block.items[index],
          width: side,
          // The pictures change sides down the page and across it.
          turned: (index ~/ columns + index % columns).isOdd,
        ),
      ),
    );
  }

  Widget _songs(BuildContext context, double width) {
    final songs = block.items;
    final leads =
        (ranked || block.form == FeedForm.picks) &&
        songs.length > FeedPodium.places;
    final from = leads ? FeedPodium.places : 0;
    final columns = width >= 1240
        ? 3
        : width >= 680
        ? 2
        : 1;
    return SliverMainAxisGroup(
      slivers: [
        if (leads)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: FeedPodium(
                host: host,
                section: tags,
                songs: songs,
                width: width,
                ranked: ranked,
              ),
            ),
          ),
        SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
            mainAxisExtent: feedSongHeight(context),
          ),
          itemCount: songs.length - from,
          itemBuilder: (context, index) => FeedSongRow(
            key: ValueKey(songs[index + from].id),
            host: host,
            section: tags,
            song: songs[index + from],
            among: songs,
            rank: ranked ? index + from + 1 : null,
            first: false,
            last: false,
            corners: feedBlockCorners(
              context,
              index,
              columns: columns,
              count: songs.length - from,
              outer: 20,
              inner: 4,
              above: leads,
            ),
          ),
        ),
      ],
    );
  }
}
