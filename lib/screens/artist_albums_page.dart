part of 'artist_screen.dart';

/// Space between the covers of a Material phone shelf.
const _materialShelfGap = 12.0;

bool _isMaterialPhone(BuildContext context) =>
    !context.isMornye && !isDesktopPlatform;

/// Corner of an artist's album cover: the shelf card's 16 dp on a Material
/// phone, 8 elsewhere.
double _albumCoverRadius(BuildContext context) =>
    _isMaterialPhone(context) ? 16 : 8;

/// One artist shelf as a grid of covers. The list stays with the artist page,
/// which keeps loading its pages here while this grid scrolls.
class _ArtistAlbumsPage extends StatelessWidget {
  const _ArtistAlbumsPage({
    required this.title,
    required this.albums,
    required this.loadingMore,
    required this.changes,
    required this.onLoadMore,
    required this.onOpen,
    required this.showTypeBadge,
  });

  final String title;
  final List<ArtistAlbum> Function() albums;
  final bool Function() loadingMore;
  final Listenable changes;
  final VoidCallback onLoadMore;
  final ValueChanged<ArtistAlbum> onOpen;
  final bool showTypeBadge;

  // A grid shorter than its pane never scrolls, so metric changes count too.
  bool _onMetrics(ScrollMetrics metrics) {
    if (metrics.extentAfter < 480) onLoadMore();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final captionHeight =
        artistAlbumSectionHeight(context) - artistAlbumTileSize(context);
    return Scaffold(
      body: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) => _onMetrics(notification.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (notification) => _onMetrics(notification.metrics),
          child: CustomScrollView(
            slivers: [
              AppSliverHeader.page(title: title),
              ListenableBuilder(
                listenable: changes,
                builder: (context, _) {
                  final items = albums();
                  return SliverMainAxisGroup(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        sliver: SliverLayoutInfoBuilder<double>(
                          select: (constraints) => constraints.crossAxisExtent,
                          builder: (context, width) {
                            const gap = 12.0;
                            final fit =
                                (width + gap) ~/ (searchCoverMinExtent + gap);
                            final count = fit < 2 ? 2 : fit;
                            final cover = (width - gap * (count - 1)) / count;
                            return SliverGrid.builder(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: count,
                                    crossAxisSpacing: gap,
                                    mainAxisSpacing: gap,
                                    mainAxisExtent: cover + captionHeight,
                                  ),
                              itemCount: items.length,
                              itemBuilder: (context, index) => _ArtistAlbumCell(
                                key: ValueKey(items[index].id),
                                album: items[index],
                                coverSize: cover,
                                showTypeBadge: showTypeBadge,
                                onTap: () => onOpen(items[index]),
                              ),
                            );
                          },
                        ),
                      ),
                      if (loadingMore())
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: AppLoadingIndicator(size: 24)),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const NavBarSliverSpacer(),
            ],
          ),
        ),
      ),
    );
  }
}

/// A shelf title that opens the grid itself, marked by a chevron after the
/// text (Mornye, and Material phones).
class _AlbumShelfChevronHeading extends StatelessWidget {
  const _AlbumShelfChevronHeading({
    required this.label,
    required this.onTap,
    required this.child,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: context.l10n.searchShowAllCategory(label),
    onTap: onTap,
    excludeSemantics: true,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: TvTapTarget(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: _isMaterialPhone(context) ? 48 : 44,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: _isMaterialPhone(context) ? 2 : 4,
            children: [
              Flexible(child: child),
              Icon(
                _isMaterialPhone(context)
                    ? Icons.chevron_right_rounded
                    : mornyeArrowForward,
                size: _isMaterialPhone(context) ? 24 : 15,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ArtistAlbumCell extends StatelessWidget {
  const _ArtistAlbumCell({
    super.key,
    required this.album,
    required this.coverSize,
    required this.showTypeBadge,
    required this.onTap,
  });

  final ArtistAlbum album;
  final double coverSize;
  final bool showTypeBadge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox.square(
          dimension: coverSize,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _ArtistAlbumCover(album: album, size: coverSize),
              DesktopCoverHover(
                borderRadius: BorderRadius.circular(_albumCoverRadius(context)),
              ),
              if (showTypeBadge && !_isMaterialPhone(context))
                _ArtistAlbumTypeBadge(album: album),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _ArtistAlbumCaption(album: album, showType: showTypeBadge),
        ),
      ],
    );
    return MornyeZoomSource(
      radius: _albumCoverRadius(context),
      child: Semantics(
        button: true,
        label: context.l10n.a11yOpenAlbum(album.name),
        // A phone's cell gives under a press, as Home's shelf tiles do.
        child: PhonePressable(
          builder: (context, pressed) => pressed == null
              ? TvTapTarget(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap,
                  child: body,
                )
              : ShelfTileInk(
                  onTap: onTap,
                  onHighlightChanged: pressed,
                  borderRadius: BorderRadius.circular(
                    _albumCoverRadius(context),
                  ),
                  child: body,
                ),
        ),
      ),
    );
  }
}

/// The cover of a shelf or grid tile, which saves from its own menu.
class _ArtistAlbumCover extends StatelessWidget {
  const _ArtistAlbumCover({
    required this.album,
    required this.size,
    this.enabled = true,
  });

  final ArtistAlbum album;
  final double size;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fallback = Container(
      color: colorScheme.surfaceContainerHighest,
      child: Icon(
        context.adaptiveIcon(Icons.album),
        color: colorScheme.onSurfaceVariant,
        size: 40,
      ),
    );
    return DownloadableCover(
      coverUrl: album.coverUrl,
      baseName: '${album.artists} - ${album.name}',
      enabled: enabled,
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(_albumCoverRadius(context)),
          child: album.coverUrl != null
              ? CachedCoverImage(
                  imageUrl: album.coverUrl!,
                  fit: BoxFit.cover,
                  // The shelf behind a grid has most covers at its own size.
                  placeholder: (context, url) => CoverStandIn(
                    [url],
                    orElse: ShimmerLoading(
                      child: Container(
                        color: colorScheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  errorWidget: (context, url, error) => fallback,
                )
              : fallback,
        ),
      ),
    );
  }
}

class _ArtistAlbumTypeBadge extends StatelessWidget {
  const _ArtistAlbumTypeBadge({required this.album});

  final ArtistAlbum album;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    start: 6,
    bottom: 6,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        album.albumType == 'ep'
            ? context.l10n.releaseTypeEp
            : context.l10n.releaseTypeSingle,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// The line under an album's name: its year with its type or song count.
String _albumDetails(
  BuildContext context,
  ArtistAlbum album, {
  bool showType = false,
}) {
  final date = album.releaseDate;
  final year = date.length >= 4 ? date.substring(0, 4) : date;
  return [
    if (year.isNotEmpty) year,
    if (showType)
      album.albumType == 'ep'
          ? context.l10n.releaseTypeEp
          : context.l10n.releaseTypeSingle
    else if (album.totalTracks > 0)
      context.l10n.tracksCount(album.totalTracks),
  ].join(' · ');
}

class _ArtistAlbumCaption extends StatelessWidget {
  const _ArtistAlbumCaption({required this.album, this.showType = false});

  final ArtistAlbum album;

  /// A Material phone names a single or EP here instead of on the cover.
  final bool showType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final material = _isMaterialPhone(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            album.name,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: material ? FontWeight.w600 : FontWeight.w500,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          _albumDetails(context, album, showType: material && showType),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
