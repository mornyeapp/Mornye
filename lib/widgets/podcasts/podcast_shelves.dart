import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/screens/podcasts/podcast_list_screens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_show_tiles.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/spoken/spoken_press.dart';

/// The directory's top-level show categories, the most browsed first.
enum PodcastCategory {
  news('1489'),
  comedy('1303'),
  trueCrime('1488'),
  society('1324'),
  technology('1318'),
  business('1321'),
  education('1304'),
  health('1512'),
  history('1487'),
  science('1533'),
  sports('1545'),
  arts('1301'),
  music('1310'),
  tvFilm('1309'),
  fiction('1483'),
  kids('1305'),
  leisure('1502'),
  religion('1314'),
  government('1511');

  const PodcastCategory(this.genreId);

  /// The directory's id of the category's chart.
  final String genreId;

  String label(AppLocalizations l10n) => switch (this) {
    news => l10n.podcastCategoryNews,
    comedy => l10n.podcastCategoryComedy,
    trueCrime => l10n.podcastCategoryTrueCrime,
    society => l10n.podcastCategorySociety,
    technology => l10n.podcastCategoryTechnology,
    business => l10n.podcastCategoryBusiness,
    education => l10n.podcastCategoryEducation,
    health => l10n.podcastCategoryHealth,
    history => l10n.podcastCategoryHistory,
    science => l10n.podcastCategoryScience,
    sports => l10n.podcastCategorySports,
    arts => l10n.podcastCategoryArts,
    music => l10n.podcastCategoryMusic,
    tvFilm => l10n.podcastCategoryTvFilm,
    fiction => l10n.podcastCategoryFiction,
    kids => l10n.podcastCategoryKids,
    leisure => l10n.podcastCategoryLeisure,
    religion => l10n.podcastCategoryReligion,
    government => l10n.podcastCategoryGovernment,
  };
}

/// A followed show as a cover tile, its new episodes counted under it.
Widget podcastFollowedShowTile(
  BuildContext context,
  PodcastShowSummary summary, {
  double? width,
}) {
  final l10n = context.l10n;
  final show = summary.show;
  final count = summary.newEpisodes;
  return SpokenPress(
    key: ValueKey(show.id),
    reads: () => podcastShowReads(show.id),
    child: PodcastShowTile(
      width: width,
      title: show.title,
      subtitle: count > 0 ? l10n.podcastNewCount(count) : show.author,
      highlight: count > 0,
      semanticLabel: count > 0
          ? l10n.podcastShowNewLabel(show.title, count)
          : show.title,
      imageUrl: show.imageUrl,
      onTap: () => openPodcastShow(context, show.feedUrl),
    ),
  );
}

/// Cover tiles side by side. A null [itemBuilder] draws them loading.
class PodcastTileShelf extends StatelessWidget {
  const PodcastTileShelf({
    super.key,
    required this.storageId,
    required this.inset,
    required this.itemCount,
    required this.itemBuilder,
  });

  /// Names the shelf's saved scroll offset, apart from the page's own.
  final String storageId;
  final double inset;
  final int itemCount;

  /// Builds the tile at an index at the given width.
  final Widget Function(BuildContext context, int index, double width)?
  itemBuilder;

  @override
  Widget build(BuildContext context) {
    final builder = itemBuilder;
    // A Mornye computer takes the reference app's 204pt tiles, 20 apart.
    final desktopMornye = isDesktopPlatform && context.isMornye;
    final size = desktopMornye
        ? 204.0
        : isDesktopPlatform
        ? 168.0
        : context.isMornye
        ? 160.0
        // Home's shelf covers on a Material phone or tablet.
        : materialRefreshedLayout(context)
        ? 148.0
        : 128.0;
    final gap = desktopMornye ? 20.0 : (context.isMornye ? 16.0 : 12.0);
    final height = size + MediaQuery.textScalerOf(context).scale(52);
    if (builder == null) {
      return SizedBox(
        height: height,
        child: ShimmerLoading(
          child: ListView.separated(
            physics: const NeverScrollableScrollPhysics(),
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: inset),
            itemCount: 6,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (context, _) => PodcastShowTileSkeleton(width: size),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: DesktopScrollArrows(
        builder: (context, controller) => ListView.separated(
          key: PageStorageKey('podcast-shelf:$storageId'),
          controller: controller,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: inset),
          itemCount: itemCount,
          separatorBuilder: (_, _) => SizedBox(width: gap),
          itemBuilder: (context, index) => builder(context, index, size),
        ),
      ),
    );
  }
}

/// Followed shows as a grid of covers, or its skeleton without a builder.
class PodcastShowGrid extends StatelessWidget {
  const PodcastShowGrid({
    super.key,
    required this.inset,
    required this.itemCount,
    required this.itemBuilder,
  });

  final double inset;
  final int itemCount;
  final IndexedWidgetBuilder? itemBuilder;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    final spacing = mornye ? 16.0 : 12.0;
    final maxExtent = isDesktopPlatform ? 200.0 : (mornye ? 170.0 : 150.0);
    final textHeight = MediaQuery.textScalerOf(context).scale(52);
    final builder = itemBuilder;
    if (builder == null) {
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        sliver: SliverToBoxAdapter(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final columns = ((width + spacing) / (maxExtent + spacing))
                  .ceil()
                  .clamp(2, 12);
              final cell = (width - (columns - 1) * spacing) / columns;
              return ShimmerLoading(
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: spacing,
                    crossAxisSpacing: spacing,
                    mainAxisExtent: cell + textHeight,
                  ),
                  itemCount: itemCount,
                  itemBuilder: (context, _) => const PodcastShowTileSkeleton(),
                ),
              );
            },
          ),
        ),
      );
    }
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      sliver: SliverLayoutInfoBuilder<double>(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, width) {
          final columns = ((width + spacing) / (maxExtent + spacing))
              .ceil()
              .clamp(2, 12);
          final cell = (width - (columns - 1) * spacing) / columns;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: spacing,
              crossAxisSpacing: spacing,
              mainAxisExtent: cell + textHeight,
            ),
            itemCount: itemCount,
            itemBuilder: builder,
          );
        },
      ),
    );
  }
}

/// A chart of the listener's country as a shelf of covers under [title]:
/// the whole chart, or one category's by [genreId].
class PodcastChartShelf extends ConsumerWidget {
  const PodcastChartShelf({
    super.key,
    required this.title,
    required this.inset,
    this.genreId,
    this.quiet = false,
  });

  final String title;
  final double inset;
  final String? genreId;

  /// Hides the shelf when its chart fails, where another one already
  /// reports the directory.
  final bool quiet;

  static const _limit = 20;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chart = ref.watch(podcastChartProvider(genreId));
    final results = chart.value;
    final storageId = 'chart:${genreId ?? ''}';
    final Widget body;
    if (results != null) {
      if (results.isEmpty) return const SizedBox.shrink();
      final shown = results.take(_limit).toList(growable: false);
      body = PodcastTileShelf(
        storageId: storageId,
        inset: inset,
        itemCount: shown.length,
        itemBuilder: (context, index, width) {
          final result = shown[index];
          return PodcastShowTile(
            key: ValueKey(result.feedUrl),
            width: width,
            title: result.title,
            subtitle: result.author,
            imageUrl: result.imageUrl,
            onTap: () =>
                openPodcastShow(context, result.feedUrl, known: result),
          );
        },
      );
    } else if (chart.hasError) {
      if (quiet) return const SizedBox.shrink();
      body = PodcastDirectoryErrorState(
        error: chart.error,
        inSection: true,
        onRetry: () => ref.invalidate(podcastChartProvider(genreId)),
      );
    } else {
      body = PodcastTileShelf(
        storageId: storageId,
        inset: inset,
        itemCount: 0,
        itemBuilder: null,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PodcastSectionTitle(
          title: title,
          inset: inset,
          onShowAll: results == null
              ? null
              : () => pushPage<void>(
                  context,
                  (_) => PodcastChartScreen(
                    genreId: genreId,
                    title: genreId == null ? null : title,
                  ),
                ),
        ),
        body,
      ],
    );
  }
}
