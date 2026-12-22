import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_row.dart';
import 'package:mornye/widgets/podcasts/podcast_shelves.dart';
import 'package:mornye/widgets/podcasts/podcast_show_tiles.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show MediaRowColumns, radioStationSkeletonSliver;
import 'package:mornye/widgets/track_card.dart';

/// The newest episodes across followed shows.
class PodcastLatestScreen extends ConsumerWidget {
  const PodcastLatestScreen({super.key});

  Future<void> _refresh(BuildContext context, WidgetRef ref) async {
    final result = await ref.read(podcastsProvider.notifier).refreshAll();
    if (!context.mounted || result.failures.isEmpty) return;
    showPodcastMessage(
      context,
      context.l10n.podcastRefreshFailed(result.failures.length),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = ref.watch(podcastLatestProvider);
    final views = latest.value;
    return Scaffold(
      body: AppRefreshIndicator(
        onRefresh: () => _refresh(context, ref),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            AppSliverHeader.page(title: context.l10n.podcastNewEpisodes),
            AppRefreshIndicator.sliver(),
            ...fadeLoadedState(
              context,
              loading: views == null,
              key: const ValueKey('podcast-latest-state'),
              [
                if (views == null)
                  podcastListSkeletonSliver(context, count: 8)
                else if (views.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: PodcastEmptyNote(
                      icon: Icons.podcasts,
                      title: context.l10n.podcastEmptyTitle,
                      message: context.l10n.podcastEmptyMessage,
                    ),
                  )
                else
                  PodcastEpisodeSliver(
                    views: views,
                    showShowTitle: true,
                    across: true,
                  ),
              ],
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }
}

/// A lazy connected run of episode rows, the run itself as the queue. A
/// refreshed wide pane sets it in two columns, read [across] in a long list.
class PodcastEpisodeSliver extends StatelessWidget {
  const PodcastEpisodeSliver({
    super.key,
    required this.views,
    this.showShowTitle = false,
    this.across = false,
  });

  final List<PodcastEpisodeView> views;
  final bool showShowTitle;
  final bool across;

  @override
  Widget build(BuildContext context) => _podcastRows(
    context,
    count: views.length,
    across: across,
    itemKey: (index) => ValueKey(views[index].id),
    itemBuilder: (context, index) => PodcastEpisodeRow(
      view: views[index],
      queue: views,
      index: index,
      showShowTitle: showShowTitle,
    ),
  );
}

/// A connected run of podcast rows. A Mornye computer keeps the Downloads
/// page's gutter; elsewhere the Radio tab's columns.
Widget _podcastRows(
  BuildContext context, {
  required int count,
  required bool across,
  required Key Function(int index) itemKey,
  required IndexedWidgetBuilder itemBuilder,
}) {
  if (!(context.isMornye && isDesktopPlatform)) {
    return MediaRowColumns(
      inset: wideListInset(context),
      count: count,
      across: across,
      itemKey: itemKey,
      itemBuilder: itemBuilder,
    );
  }
  final inset = desktopMediaListInset(context, detail: false);
  return SliverPadding(
    padding: EdgeInsetsDirectional.only(start: inset, end: inset - 8),
    sliver: SliverList.builder(
      itemCount: count,
      itemBuilder: (context, index) => TrackCardSegment.at(
        key: itemKey(index),
        index: index,
        count: count,
        child: itemBuilder(context, index),
      ),
    ),
  );
}

/// A podcast list's rows while they load: the boxed rows of the Radio tab
/// on a refreshed wide pane, the song list's elsewhere.
Widget podcastListSkeletonSliver(BuildContext context, {required int count}) =>
    materialWideLayout(context)
    ? radioStationSkeletonSliver(context, count: count, across: true)
    : SliverToBoxAdapter(
        child: TrackListSkeleton(itemCount: count, underHeader: false),
      );

/// A lazy connected run of shows found by a search or the chart. A
/// [ranked] chart numbers its rows on a Mornye computer.
class PodcastShowSliver extends StatelessWidget {
  const PodcastShowSliver({
    super.key,
    required this.results,
    this.ranked = false,
  });

  final List<PodcastSearchResult> results;
  final bool ranked;

  @override
  Widget build(BuildContext context) => _podcastRows(
    context,
    count: results.length,
    across: true,
    itemKey: (index) => ValueKey(results[index].feedUrl),
    itemBuilder: (context, index) =>
        PodcastShowRow(result: results[index], rank: ranked ? index + 1 : null),
  );
}

/// Why a search or the chart failed, and Try again.
class PodcastDirectoryErrorState extends StatelessWidget {
  const PodcastDirectoryErrorState({
    super.key,
    required this.error,
    required this.onRetry,
    this.inSection = false,
  });

  final Object? error;
  final VoidCallback onRetry;

  /// A shelf of a longer page, where a phone shows the shared notice.
  final bool inSection;

  @override
  Widget build(BuildContext context) => context.isMornye && isDesktopPlatform
      ? NetworkDesktopNote(
          message: podcastDirectoryErrorText(context, error),
          action: NetworkDesktopCapsule(
            label: context.l10n.podcastTryAgain,
            onPressed: onRetry,
          ),
        )
      : inSection && materialRefreshedLayout(context)
      ? Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.tokens.gapLg + wideListInset(context),
          ),
          child: ErrorCard(
            error: podcastDirectoryErrorText(context, error),
            title: context.l10n.podcastDirectoryErrorTitle,
            icon: Icons.cloud_off_outlined,
            inline: true,
            colorScheme: Theme.of(context).colorScheme,
            onRetry: onRetry,
          ),
        )
      // The refreshed look names what failed and puts the reason under it.
      : materialRefreshedLayout(context)
      ? EmptyState(
          icon: Icons.cloud_off_outlined,
          title: context.l10n.podcastDirectoryErrorTitle,
          message: podcastDirectoryErrorText(context, error),
          action: ExpressiveButton(
            tonal: true,
            onPressed: onRetry,
            icon: const AppIcon(Icons.refresh),
            child: Text(context.l10n.podcastTryAgain),
          ),
        )
      : EmptyState(
          icon: Icons.cloud_off_outlined,
          title: podcastDirectoryErrorText(context, error),
          action: ExpressiveButton(
            tonal: true,
            onPressed: onRetry,
            icon: const AppIcon(Icons.refresh),
            child: Text(context.l10n.podcastTryAgain),
          ),
        );
}

/// An empty list: the phone's [EmptyState], or on a Mornye computer a
/// short centered gray line with the message under it.
class PodcastEmptyNote extends StatelessWidget {
  const PodcastEmptyNote({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });

  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) => context.isMornye && isDesktopPlatform
      ? NetworkDesktopNote(message: title, detail: message)
      : EmptyState(icon: icon, title: title, message: message);
}

/// Every followed show as a grid of covers.
class PodcastShowsScreen extends ConsumerWidget {
  const PodcastShowsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shows = ref.watch(podcastsProvider.select((state) => state.shows));
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: context.l10n.podcastYourShows),
          SliverPadding(
            padding: EdgeInsets.only(top: context.tokens.gapMd),
            sliver: PodcastShowGrid(
              inset: podcastShelfInset(context),
              itemCount: shows.length,
              itemBuilder: (context, index) =>
                  podcastFollowedShowTile(context, shows[index]),
            ),
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}

/// A whole chart of the listener's country: the popular shows, or those of
/// one category by [genreId] under its [title].
class PodcastChartScreen extends ConsumerWidget {
  const PodcastChartScreen({super.key, this.genreId, this.title});

  final String? genreId;

  /// Null names the page after the popular chart.
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chart = ref.watch(podcastChartProvider(genreId));
    final results = chart.value;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(
            title: title ?? context.l10n.podcastPopularTitle,
          ),
          ...fadeLoadedState(
            context,
            loading: results == null && !chart.hasError,
            key: const ValueKey('podcast-chart-state'),
            [
              if (results != null && results.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: PodcastEmptyNote(
                    icon: Icons.podcasts,
                    title: context.l10n.podcastEmptyTitle,
                  ),
                )
              else if (results != null)
                PodcastShowSliver(results: results, ranked: true)
              else if (chart.hasError)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: PodcastDirectoryErrorState(
                    error: chart.error,
                    onRetry: () =>
                        ref.invalidate(podcastChartProvider(genreId)),
                  ),
                )
              else
                podcastListSkeletonSliver(context, count: 10),
            ],
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}
