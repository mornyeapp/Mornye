import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_scaffold.dart';

/// A show's page while its feed loads: the cover, the texts and the episodes
/// in the places they will take, so nothing moves as they arrive.
class ShowPlaceholder extends StatefulWidget {
  const ShowPlaceholder({super.key});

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
    return CollectionScaffold(
      scrollController: _scroll,
      isSelectionMode: false,
      onExitSelectionMode: () {},
      backgroundColor: scheme.surface,
      appBar: AlbumDetailHeader(
        title: '',
        titlePlaceholder: const ShimmerLoading(
          child: SkeletonBox(width: 240, height: 32),
        ),
        hero: HeroPictureKind.cover,
        heroFigure: const ShimmerLoading(
          child: SkeletonBox(width: 88, height: 48),
        ),
        expandedHeight: 0,
        showTitleInAppBar: false,
        background: const SizedBox(),
        coverBuilder: (context, _) => ColoredBox(
          key: const ValueKey('show-cover'),
          color: SkeletonBox.colorFor(context),
        ),
        subtitle: CollectionHeaderSkeletonRows.subtitle(context),
      ),
      slivers: const [
        SliverToBoxAdapter(child: TrackListSkeleton(itemCount: 8)),
      ],
    );
  }
}
