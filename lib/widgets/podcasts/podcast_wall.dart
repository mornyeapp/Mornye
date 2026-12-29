import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/screens/podcasts/podcast_list_screens.dart';
import 'package:mornye/widgets/browse_widgets.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_shelves.dart';
import 'package:mornye/widgets/podcasts/podcast_show_tiles.dart';
import 'package:mornye/widgets/radio/media_wall.dart';
import 'package:mornye/widgets/spoken/spoken_press.dart';

/// The Podcasts page on a computer: the listener's own shows, the popular
/// ones and the categories in a column at the start, and what is chosen as
/// a wall of covers beside it.
class PodcastWall extends ConsumerStatefulWidget {
  const PodcastWall({
    super.key,
    this.loading = false,
    required this.header,
    required this.results,
    required this.own,
    required this.onLeaveSearch,
    required this.refreshing,
  });

  /// Until the listener's own shows and episodes are read.
  final bool loading;

  /// The slivers over the wall, with the page's title and tools.
  final List<Widget> header;

  /// The search's results, which take the wall's place; null without one.
  final List<Widget>? results;

  /// The started and the new episodes, over the followed shows.
  final List<Widget> own;

  /// Clears the search as a choice of the column is made.
  final VoidCallback onLeaveSearch;

  /// Whether the feeds are being checked.
  final bool refreshing;

  @override
  ConsumerState<PodcastWall> createState() => _PodcastWallState();
}

/// What the wall shows: the listener's own shows, or a chart, of one
/// [category] or of all.
typedef _Pick = ({bool own, PodcastCategory? category});

class _PodcastWallState extends ConsumerState<PodcastWall> {
  final _scroll = ScrollController();

  /// Null until the listener chooses: their own shows once there are any.
  _Pick? _pick;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _choose(_Pick pick, _Pick shown) {
    widget.onLeaveSearch();
    setState(() => _pick = pick);
    // Another list starts at its top, with the header as it stands.
    if (pick != shown && _scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final shows = ref.watch(podcastsProvider.select((state) => state.shows));
    final hasOwn = shows.isNotEmpty || widget.own.isNotEmpty;
    // Which of the two leads is known once the shows are read.
    final waiting =
        widget.loading && (_pick?.own ?? true) && widget.results == null;
    final pick = _pick ?? (own: waiting || hasOwn, category: null);
    final results = widget.results;
    final choices = <({String label, _Pick pick})>[
      (label: l10n.podcastYourShows, pick: (own: true, category: null)),
      (label: l10n.podcastPopular, pick: (own: false, category: null)),
      for (final category in PodcastCategory.values)
        (label: category.label(l10n), pick: (own: false, category: category)),
    ];
    bool selected(_Pick choice) =>
        results == null && !(waiting && _pick == null) && choice == pick;
    return MediaWallPane(
      storageId: 'podcasts',
      controller: _scroll,
      header: widget.header,
      busyLabel: widget.refreshing && results == null
          ? l10n.podcastRefreshing
          : null,
      column: [
        for (final choice in choices)
          MediaColumnRow(
            label: choice.label,
            selected: selected(choice.pick),
            onTap: () => _choose(choice.pick, pick),
          ),
      ],
      chips: (inset) => ChoiceChipRow(
        inset: inset,
        labels: [for (final choice in choices) choice.label],
        selected: choices.indexWhere((choice) => selected(choice.pick)),
        onSelected: (index) => _choose(choices[index].pick, pick),
      ),
      content: (context, pane) => results != null
          ? [
              for (final sliver in results)
                SliverPadding(padding: _rows(pane), sliver: sliver),
            ]
          : fadeLoadedState(
              context,
              [
                if (waiting)
                  SliverPadding(
                    padding: pane,
                    sliver: const MediaWallSkeleton(),
                  )
                else if (pick.own)
                  ..._ownSlivers(context, pane, shows)
                else
                  SliverPadding(
                    padding: pane,
                    sliver: _chart(context, pick.category?.genreId),
                  ),
              ],
              loading:
                  waiting ||
                  !pick.own &&
                      ref.watch(
                        podcastChartProvider(
                          pick.category?.genreId,
                        ).select((chart) => !chart.hasValue && !chart.hasError),
                      ),
              key: const ValueKey('podcast-wall-state'),
              delayLoading: true,
            ),
    );
  }

  /// Episode rows bring the page's own margin.
  EdgeInsetsDirectional _rows(EdgeInsetsDirectional pane) {
    final margin = podcastShelfInset(context);
    return EdgeInsetsDirectional.only(
      start: pane.start - margin,
      end: math.max(0, pane.end - margin),
    );
  }

  List<Widget> _ownSlivers(
    BuildContext context,
    EdgeInsetsDirectional pane,
    List<PodcastShowSummary> shows,
  ) {
    final l10n = context.l10n;
    if (shows.isEmpty && widget.own.isEmpty) {
      return [
        SliverPadding(
          padding: pane,
          sliver: SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.podcasts,
              title: l10n.podcastEmptyTitle,
              message: l10n.podcastEmptyMessage,
            ),
          ),
        ),
      ];
    }
    return [
      for (final sliver in widget.own)
        SliverPadding(padding: _rows(pane), sliver: sliver),
      if (shows.isNotEmpty) ...[
        if (widget.own.isNotEmpty)
          SliverPadding(
            padding: _rows(pane),
            sliver: SliverToBoxAdapter(
              child: PodcastSectionTitle(
                title: l10n.podcastYourShows,
                inset: podcastPageInset(context),
              ),
            ),
          ),
        SliverPadding(
          padding: pane,
          sliver: PodcastCoverWall(
            shows: [
              for (final summary in shows)
                (
                  title: summary.show.title,
                  author: summary.show.author,
                  imageUrl: summary.show.imageUrl,
                  feedUrl: summary.show.feedUrl,
                  newEpisodes: summary.newEpisodes,
                ),
            ],
          ),
        ),
      ],
    ];
  }

  Widget _chart(BuildContext context, String? genreId) {
    final chart = ref.watch(podcastChartProvider(genreId));
    final results = chart.value;
    if (results == null && !chart.hasError) return const MediaWallSkeleton();
    if (results == null) {
      return SliverToBoxAdapter(
        child: PodcastDirectoryErrorState(
          error: chart.error,
          onRetry: () => ref.invalidate(podcastChartProvider(genreId)),
        ),
      );
    }
    if (results.isEmpty) {
      return SliverToBoxAdapter(
        child: PodcastEmptyNote(
          icon: Icons.podcasts,
          title: context.l10n.podcastEmptyTitle,
        ),
      );
    }
    return PodcastCoverWall(
      key: ValueKey(genreId),
      shows: [
        for (final result in results)
          (
            title: result.title,
            author: result.author,
            imageUrl: result.imageUrl,
            feedUrl: result.feedUrl,
            newEpisodes: 0,
          ),
      ],
    );
  }
}

typedef PodcastWallShow = ({
  String title,
  String author,
  String? imageUrl,
  String feedUrl,
  int newEpisodes,
});

/// Shows as a wall of covers, the first one twice as large.
class PodcastCoverWall extends StatelessWidget {
  const PodcastCoverWall({super.key, required this.shows});

  final List<PodcastWallShow> shows;

  @override
  Widget build(BuildContext context) => SliverMediaWall(
    items: shows,
    tile: (show, place) =>
        _ShowTile(key: ValueKey(show.feedUrl), show: show, large: place.large),
  );
}

class _ShowTile extends StatelessWidget {
  const _ShowTile({super.key, required this.show, required this.large});

  final PodcastWallShow show;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final count = show.newEpisodes;
    void open() => openPodcastShow(
      context,
      show.feedUrl,
      known: PodcastSearchResult(
        title: show.title,
        author: show.author,
        feedUrl: show.feedUrl,
        imageUrl: show.imageUrl,
      ),
    );
    final tile = Semantics(
      button: true,
      label: count > 0
          ? l10n.podcastShowNewLabel(show.title, count)
          : '${show.title}, ${show.author}',
      onTap: open,
      excludeSemantics: true,
      child: MediaWallTile(
        large: large,
        onTap: open,
        artwork: PodcastArtwork(
          url: show.imageUrl,
          borderRadius: mediaWallRadius(context, large: large),
        ),
        mark: count > 0 ? _NewMark(label: l10n.podcastNewCount(count)) : null,
        detail: (context) => MediaWallDetail(
          title: show.title,
          line: count > 0 ? l10n.podcastNewCount(count) : show.author,
          large: large,
          lines: 2,
        ),
      ),
    );
    return SpokenPress(
      reads: () => podcastShowReads(podcastShowId(show.feedUrl)),
      child: tile,
    );
  }
}

/// How many episodes of a show are new, on its cover.
class _NewMark extends StatelessWidget {
  const _NewMark({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: mediaMarkShade,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
