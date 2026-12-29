import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/providers/podcast_episode_sort_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/screens/podcasts/podcast_show_screen.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/cover_caption.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show mediaRowCoverRadius, mediaRowCoverSize, mediaRowStyle;
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/spoken/spoken_now.dart';
import 'package:mornye/widgets/track_card.dart';

/// Opens the show behind [feedUrl], followed or not. [known] is what the
/// row it opens from shows of it.
Future<void> openPodcastShow(
  BuildContext context,
  String feedUrl, {
  PodcastSearchResult? known,
}) => pushPage<void>(
  context,
  (_) => PodcastShowScreen(feedUrl: feedUrl, known: known),
);

/// What the page of the followed show [showId] reads on this device.
List<ProviderListenable<Object?>> podcastShowReads(String showId) => [
  podcastEpisodesProvider(showId),
  podcastEpisodeSortsProvider,
  spokenSpeedProvider(showId),
];

/// A show found by a search or the chart: cover, title, author and genre.
class PodcastShowRow extends StatelessWidget {
  const PodcastShowRow({super.key, required this.result, this.rank});

  final PodcastSearchResult result;

  /// The place in a chart, shown on a Mornye computer.
  final int? rank;

  @override
  Widget build(BuildContext context) {
    void open() => openPodcastShow(context, result.feedUrl, known: result);
    final details = [
      if (result.author.trim().isNotEmpty) result.author.trim(),
      if (result.genre case final genre? when genre.trim().isNotEmpty)
        genre.trim(),
    ];
    if (context.isMornye && isDesktopPlatform) {
      final artwork = PodcastArtwork(
        url: result.imageUrl,
        size: DesktopMediaRowLayout.cover,
        borderRadius: BorderRadius.zero,
      );
      final rank = this.rank;
      final last =
          context
              .dependOnInheritedWidgetOfExactType<TrackCardSegment>()
              ?.last ??
          false;
      if (rank == null) {
        return DesktopMediaRow(
          title: result.title,
          cover: artwork,
          subtitle: details.isEmpty ? null : Text(details.join(' · ')),
          rule: !last,
          onTap: open,
        );
      }
      // A chart reads as the desktop's other ranked lists.
      return Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: DesktopRankRow(
            rank: rank,
            artwork: artwork,
            title: result.title,
            subtitle: details.join(' · '),
            rule: !last,
          ),
        ),
      );
    }
    return TrackCard(
      style: mediaRowStyle(context),
      leadingArtwork: true,
      leadingRadius: mediaRowCoverRadius(context),
      leading: PodcastArtwork(
        url: result.imageUrl,
        size: mediaRowCoverSize(context),
        borderRadius: mediaRowCoverRadius(context),
      ),
      title: result.title,
      subtitle: details.isEmpty
          ? null
          : Text(
              details.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      onTap: open,
    );
  }
}

/// The corner radius of a show cover in a grid or shelf: 6 on a Mornye
/// computer, as the reference app's station tiles, 16 in the refreshed
/// Material look.
double podcastCoverRadius(BuildContext context) =>
    materialRefreshedLayout(context)
    ? materialTileCoverRadius
    : !context.isMornye
    ? context.tokens.radiusCover
    : isDesktopPlatform
    ? 6
    : 10;

/// A show cover with its title and one line under it, for the grid of
/// followed shows and the chart shelf.
class PodcastShowTile extends StatelessWidget {
  const PodcastShowTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.onTap,
    this.highlight = false,
    this.semanticLabel,
    this.width,
  });

  final String title;
  final String subtitle;
  final String? imageUrl;
  final VoidCallback onTap;

  /// Shows [subtitle] in the accent, as a count of new episodes.
  final bool highlight;
  final String? semanticLabel;

  /// Null fills the grid cell.
  final double? width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final radius = BorderRadius.circular(podcastCoverRadius(context));
    return Semantics(
      button: true,
      label: semanticLabel ?? '$title, $subtitle',
      excludeSemantics: true,
      child: PhonePressable(
        builder: (_, pressed) => ShelfTileInk(
          onHighlightChanged: pressed,
          onTap: onTap,
          borderRadius: radius,
          child: SizedBox(
            width: width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: PodcastArtwork(url: imageUrl, borderRadius: radius),
                ),
                SizedBox(height: coverCaptionGap(context)),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: coverCaptionStyle(
                    context,
                    materialRefreshedLayout(context)
                        // Home's phone caption.
                        ? theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          )
                        : theme.textTheme.labelLarge?.copyWith(
                            color: colorScheme.onSurface,
                            // Small regular type under a cover in Mornye, as
                            // on Home.
                            fontSize: context.isMornye ? 13 : null,
                            fontWeight: context.isMornye
                                ? FontWeight.w400
                                : null,
                          ),
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: coverCaptionStyle(
                    context,
                    theme.textTheme.bodySmall?.copyWith(
                      color: highlight
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                      fontWeight: highlight ? FontWeight.w600 : null,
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

/// A cover tile while it loads: the square and two text lines.
class PodcastShowTileSkeleton extends StatelessWidget {
  const PodcastShowTileSkeleton({super.key, this.width});

  final double? width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.maxWidth;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SkeletonBox(
              width: side,
              height: side,
              borderRadius: podcastCoverRadius(context),
            ),
            const SizedBox(height: 10),
            SkeletonBox(width: side * 0.8, height: 12, borderRadius: 4),
            const SizedBox(height: 6),
            SkeletonBox(width: side * 0.5, height: 10, borderRadius: 4),
          ],
        );
      },
    ),
  );
}
