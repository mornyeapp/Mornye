import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/tv_navigation.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

typedef ExploreItemTap =
    void Function(
      ExploreItem item,
      BuildContext context, {
      int? previewCacheWidth,
    });

/// Large editorial cards requested by a home-feed provider.
class ExploreFeaturedSection extends StatelessWidget {
  final ExploreSection section;
  final ExploreItemTap onItemTap;

  /// Opens the feed, where the plain heading sits closer to the field.
  final bool first;

  const ExploreFeaturedSection({
    super.key,
    required this.section,
    required this.onItemTap,
    this.first = false,
  });

  /// Material sets the plain heading of Search's other sections; Mornye and
  /// TV (directional navigation) keep theirs.
  static bool _plain(BuildContext context) =>
      materialRefreshedLayout(context) &&
      MediaQuery.navigationModeOf(context) != NavigationMode.directional;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final plain = _plain(context);
    // The title and first card start where Home's other shelves do; the
    // cards still scroll edge to edge.
    final inset = searchSectionEdge(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 48).clamp(160.0, 560.0);
        // Decode one axis so wide editorial art keeps its ratio.
        final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context))
            .ceil()
            .clamp(320, 960);
        final imageHeight = width / 1.5;
        final headingHeight = scaler.scale(12) * 1.5;
        final titleHeight = scaler.scale(22) * 1.4;
        final artistHeight = scaler.scale(16) * 1.5;
        final descriptionHeight = scaler.scale(14) * 1.5 * 2;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                inset + (plain ? 8 : 0),
                plain && !first ? 32 : (plain ? 16 : 20),
                inset,
                12,
              ),
              child: Text(
                section.title,
                style: plain
                    ? theme.textTheme.titleLarge?.copyWith(
                        color: colors.onSurface,
                      )
                    : theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
              ),
            ),
            SizedBox(
              height:
                  headingHeight +
                  titleHeight +
                  artistHeight +
                  imageHeight +
                  descriptionHeight +
                  24,
              child: DesktopScrollArrows(
                builder: (context, controller) => ListView.builder(
                  controller: controller,
                  scrollDirection: Axis.horizontal,
                  itemExtent: width + 12,
                  padding: EdgeInsetsDirectional.fromSTEB(
                    inset,
                    0,
                    inset > 12 ? inset - 12 : 0,
                    0,
                  ),
                  itemCount: section.items.length,
                  itemBuilder: (context, index) {
                    final item = section.items[index];
                    final image = item.featuredCoverUrl?.isNotEmpty == true
                        ? item.featuredCoverUrl
                        : item.coverUrl;
                    // Only reuse the decode when the banner shows the album cover.
                    final usesCover = image != null && image == item.coverUrl;
                    final fallback = ColoredBox(
                      color: colors.surfaceContainerHighest,
                      child: Center(
                        child: Icon(
                          context.adaptiveIcon(Icons.album_outlined),
                          size: 48,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    );
                    return Padding(
                      padding: const EdgeInsetsDirectional.only(end: 12),
                      child: Builder(
                        builder: (itemContext) => Semantics(
                          button: true,
                          child: PhonePressGive(
                            child: TvTapTarget(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onItemTap(
                                item,
                                itemContext,
                                previewCacheWidth: usesCover
                                    ? cacheWidth
                                    : null,
                              ),
                              child: SizedBox(
                                width: width,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      height: headingHeight,
                                      child: Text(
                                        item.heading ?? '',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 1.5,
                                          fontWeight: FontWeight.w600,
                                          color: colors.primary,
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      height: titleHeight,
                                      child: ExplicitTrackTitle(
                                        title: item.name,
                                        explicit: item.explicit == true,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 22,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      height: artistHeight,
                                      child: Text(
                                        item.artists,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 16,
                                          height: 1.5,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        plain ? 16 : 12,
                                      ),
                                      child: SizedBox(
                                        width: width,
                                        height: imageHeight,
                                        child: image == null || image.isEmpty
                                            ? fallback
                                            : CachedCoverImage(
                                                imageUrl: image,
                                                memCacheWidth: cacheWidth,
                                                fit: BoxFit.cover,
                                                placeholder: (_, _) => fallback,
                                                errorWidget: (_, _, _) =>
                                                    fallback,
                                              ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      item.description ?? '',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        height: 1.5,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
