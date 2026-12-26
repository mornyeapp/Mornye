import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';

/// A show's page while its feed loads: the cover, the texts and the episodes
/// in the places they will take, so nothing moves as they arrive.
class ShowPlaceholder extends StatefulWidget {
  const ShowPlaceholder({super.key, this.known});

  /// What the row it opened from showed, which stands from the start.
  final PodcastSearchResult? known;

  @override
  State<ShowPlaceholder> createState() => _ShowPlaceholderState();
}

class _ShowPlaceholderState extends State<ShowPlaceholder> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final known = widget.known;
    final image = known?.imageUrl;
    final author = known?.author.trim() ?? '';
    return CollectionScaffold(
      scrollController: _scroll,
      isSelectionMode: false,
      onExitSelectionMode: () {},
      backgroundColor: scheme.surface,
      appBar: AlbumDetailHeader(
        title: known?.title ?? '',
        titlePlaceholder: known != null
            ? null
            : const ShimmerLoading(child: SkeletonBox(width: 240, height: 32)),
        hero: HeroPictureKind.cover,
        heroFigure: const ShimmerLoading(
          child: SkeletonBox(width: 88, height: 48),
        ),
        expandedHeight: 0,
        showTitleInAppBar: false,
        background: const SizedBox(),
        paletteSource: image != null && image.startsWith('http') ? image : null,
        coverBuilder: (context, size) => known == null
            ? ColoredBox(
                key: const ValueKey('show-cover'),
                color: SkeletonBox.colorFor(context),
              )
            : PodcastArtwork(
                key: const ValueKey('show-cover'),
                url: image,
                size: size,
                borderRadius: BorderRadius.zero,
              ),
        subtitle: author.isEmpty
            ? CollectionHeaderSkeletonRows.subtitle(context)
            : Builder(
                builder: (header) => Text(
                  author,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: materialHeaderSubtitleStyle(header),
                ),
              ),
      ),
      slivers: const [
        SliverToBoxAdapter(child: TrackListSkeleton(itemCount: 8)),
      ],
    );
  }
}
