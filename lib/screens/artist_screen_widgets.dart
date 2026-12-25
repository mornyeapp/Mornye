// ignore_for_file: invalid_use_of_protected_member
part of 'artist_screen.dart';

double get _mornyeSectionInset => mornyePageMargin();

const double _mornyeHighlightGap = 16;

/// Width of a highlight column: two fit the pane, and the right margin shows
/// the edge of the next one.
double _mornyeHighlightColumn(double paneWidth) => math.max(
  (paneWidth - _mornyeSectionInset * 2 - _mornyeHighlightGap) / 2,
  260,
);

class _ColumnSnapPhysics extends ScrollPhysics {
  const _ColumnSnapPhysics({required this.extent, super.parent});

  final double extent;

  @override
  _ColumnSnapPhysics applyTo(ScrollPhysics? ancestor) =>
      _ColumnSnapPhysics(extent: extent, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange) {
      return super.createBallisticSimulation(position, velocity);
    }
    final projected = position.pixels + velocity * 0.18;
    final target = ((projected / extent).round() * extent).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < toleranceFor(position).distance) {
      return null;
    }
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: toleranceFor(position),
    );
  }
}

/// Measure the heading even for a distant shelf. The horizontal list has a
/// known height, so its covers can wait for the vertical cache without moving
/// the scrollbar. Once built, keep the list and its horizontal position.
class _ArtistShelfSliver extends StatefulWidget {
  const _ArtistShelfSliver({super.key, required this.builder});

  final Widget Function(BuildContext context, bool showTiles) builder;

  @override
  State<_ArtistShelfSliver> createState() => _ArtistShelfSliverState();
}

class _ArtistShelfSliverState extends State<_ArtistShelfSliver> {
  bool _reached = false;

  @override
  Widget build(BuildContext context) => SliverLayoutInfoBuilder<bool>(
    select: (constraints) => _reached || constraints.remainingCacheExtent > 0,
    builder: (context, reached) {
      _reached = reached;
      return SliverToBoxAdapter(child: widget.builder(context, reached));
    },
  );
}

extension _ArtistScreenSections on _ArtistScreenState {
  Widget _concertsButton() => ArtistConcertsButton(
    artistName: widget.artistName,
    concerts: _concerts,
    coverUrl: widget.coverUrl ?? _headerImageUrl,
    providerId: _directMetadataProviderId(),
  );

  List<Widget> _buildHeader(
    BuildContext context,
    ColorScheme colorScheme, {
    required List<ArtistAlbum> albums,
    required bool hasDiscography,
  }) {
    String? imageUrl = _headerImageUrl;
    if (imageUrl == null || imageUrl.isEmpty) {
      imageUrl = widget.headerImageUrl;
    }
    if (imageUrl == null || imageUrl.isEmpty) {
      imageUrl = widget.coverUrl;
    }

    final hasValidImage =
        imageUrl != null &&
        imageUrl.isNotEmpty &&
        Uri.tryParse(imageUrl)?.hasAuthority == true;

    String? headerVideoUrl = _headerVideoUrl;
    if (headerVideoUrl == null || headerVideoUrl.isEmpty) {
      headerVideoUrl = widget.headerVideoUrl;
    }
    final hasMotionBanner =
        headerVideoUrl != null &&
        headerVideoUrl.isNotEmpty &&
        Uri.tryParse(headerVideoUrl)?.hasAuthority == true;

    String? listenersText;
    final listeners = _monthlyListeners ?? widget.monthlyListeners;
    if (listeners != null && listeners > 0) {
      final formatter = NumberFormat.compact();
      listenersText = context.l10n.artistMonthlyListeners(
        formatter.format(listeners),
      );
    }

    final favoriteProviderId = _directMetadataProviderId();
    final favoriteArtistId = _metadataResourceId(favoriteProviderId ?? '');
    final isFavoriteArtist = ref.watch(
      libraryCollectionsProvider.select(
        (state) => state.isFavoriteArtist(
          artistId: favoriteArtistId,
          providerId: favoriteProviderId,
        ),
      ),
    );

    // Mornye keeps the full-pane hero on desktop.
    if (isDesktopPlatform && !context.isMornye) {
      return _buildDesktopHeader(
        context,
        colorScheme,
        albums: albums,
        hasDiscography: hasDiscography,
        imageUrl: hasValidImage ? imageUrl : null,
        listenersText: listenersText,
        isFavoriteArtist: isFavoriteArtist,
      );
    }

    if (context.isMornye) {
      final showPlayer = ref.watch(playerUiEnabledProvider);
      final artwork = hasValidImage
          ? DownloadableCover(
              coverUrl: imageUrl,
              baseName: widget.artistName,
              child: CachedCoverImage(
                imageUrl: imageUrl,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                // The desktop hero spans the content pane.
                memCacheWidth: isDesktopPlatform ? 1600 : 800,
                errorWidget: (_, _, _) =>
                    const Center(child: Icon(CupertinoIcons.person, size: 80)),
              ),
            )
          : const Center(child: Icon(CupertinoIcons.person, size: 80));
      return MornyeArtistHeader(
        name: widget.artistName,
        logoUrl: _headerLogoUrl ?? widget.headerLogoUrl,
        badge: _concerts.isEmpty || isSelectionMode ? null : _concertsButton(),
        listeners: listenersText,
        showTitle: false,
        showTitleListenable: _showTitleInAppBar,
        artwork: hasMotionBanner
            ? MotionHeaderBanner(videoUrl: headerVideoUrl, fallback: artwork)
            : artwork,
        toolbarActions: isSelectionMode
            ? const []
            : [
                HeaderCircleButton(
                  icon: CupertinoIcons.square_arrow_up,
                  tooltip: context.l10n.openInOtherServices,
                  onPressed: () => _showShareSheet(context),
                ),
                HeaderMoreButton(
                  groups: () => [
                    [
                      ContextMenuAction(
                        icon: isFavoriteArtist
                            ? CupertinoIcons.star_fill
                            : CupertinoIcons.star,
                        label: isFavoriteArtist
                            ? context.l10n.artistOptionRemoveFromFavorites
                            : context.l10n.artistOptionAddToFavorites,
                        onSelected: () => _toggleFavoriteArtist(context),
                      ),
                      if (hasDiscography)
                        ContextMenuAction(
                          icon: CupertinoIcons.arrow_down,
                          label: context.l10n.discographyDownload,
                          onSelected: () => _showDiscographyOptions(
                            context,
                            colorScheme,
                            albums,
                          ),
                        ),
                    ],
                  ],
                ),
              ],
        actions: isSelectionMode
            ? const []
            : [
                // Balances the star, keeping the larger button centered.
                // Shuffle plays here, so another player keeps only the space.
                if ((_isLoadingDiscography || hasDiscography) && !showPlayer)
                  const SizedBox.square(dimension: 50)
                else if (_isLoadingDiscography || hasDiscography)
                  HeaderCircleButton(
                    icon: CupertinoIcons.shuffle,
                    buttonSize: 50,
                    iconSize: 24,
                    iconColor: Colors.white,
                    glassTintColor: Colors.white,
                    glassTintOpacity: 0.10,
                    tooltip: context.l10n.actionShuffle,
                    onPressed: () => _shuffleArtist(context),
                  ),
                if (_isLoadingDiscography)
                  const ShimmerLoading(
                    child: SkeletonBox(width: 74, height: 74, borderRadius: 37),
                  )
                else if (hasDiscography)
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    borderRadius: BorderRadius.circular(37),
                    color: colorScheme.primary,
                    onPressed: () =>
                        _showDiscographyOptions(context, colorScheme, albums),
                    child: SizedBox.square(
                      dimension: 74,
                      child: Semantics(
                        label: context.l10n.discographyDownload,
                        child: Icon(
                          CupertinoIcons.arrow_down,
                          size: 34,
                          color: colorScheme.onPrimary,
                        ),
                      ),
                    ),
                  ),
                HeaderCircleButton(
                  icon: isFavoriteArtist
                      ? CupertinoIcons.star_fill
                      : CupertinoIcons.star,
                  buttonSize: 50,
                  iconSize: 24,
                  iconColor: Colors.white,
                  glassTintColor: isFavoriteArtist
                      ? colorScheme.primary
                      : Colors.white,
                  glassTintOpacity: isFavoriteArtist ? 0.45 : 0.10,
                  tooltip: isFavoriteArtist
                      ? context.l10n.artistOptionRemoveFromFavorites
                      : context.l10n.artistOptionAddToFavorites,
                  onPressed: () => _toggleFavoriteArtist(context),
                ),
              ],
      ).buildSlivers(context);
    }
    if (collectionHeroLayout(context)) {
      return [
        _buildPortraitHeader(
          context,
          colorScheme,
          albums: albums,
          hasDiscography: hasDiscography,
          imageUrl: hasValidImage ? imageUrl : null,
          headerVideoUrl: hasMotionBanner ? headerVideoUrl : null,
          listenersText: listenersText,
          isFavoriteArtist: isFavoriteArtist,
        ),
      ];
    }
    return [
      CoverPaletteBuilder(
        imageSource: hasValidImage ? imageUrl : null,
        builder: (context, headerScheme) => _buildArtistAppBar(
          context,
          colorScheme,
          headerScheme,
          albums: albums,
          hasDiscography: hasDiscography,
          imageUrl: imageUrl,
          hasValidImage: hasValidImage,
          headerVideoUrl: headerVideoUrl,
          hasMotionBanner: hasMotionBanner,
          listenersText: listenersText,
          isFavoriteArtist: isFavoriteArtist,
        ),
      ),
    ];
  }

  /// Desktop: the round photo beside the name and actions, under a pinned
  /// toolbar, in the same column as the discography.
  List<Widget> _buildDesktopHeader(
    BuildContext context,
    ColorScheme colorScheme, {
    required List<ArtistAlbum> albums,
    required bool hasDiscography,
    required String? imageUrl,
    required String? listenersText,
    required bool isFavoriteArtist,
  }) {
    final mornye = context.isMornye;
    final placeholder = ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          mornye ? CupertinoIcons.person : Icons.person,
          size: 64,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
    return desktopDetailHeaderSlivers(
      context,
      title: widget.artistName,
      circularArtwork: true,
      paletteSource: imageUrl,
      artwork: (context, size) => imageUrl == null
          ? placeholder
          : DownloadableCover(
              coverUrl: imageUrl,
              baseName: widget.artistName,
              child: CachedCoverImage(
                imageUrl: imageUrl,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                memCacheWidth: detailHeaderCoverCacheWidth(context),
                errorWidget: (_, _, _) => placeholder,
              ),
            ),
      // Subtitle and actions are built inside the header, so they read the
      // artist image's scheme.
      subtitle: listenersText == null
          ? null
          : Builder(
              builder: (header) => Text(
                listenersText,
                style: Theme.of(header).textTheme.bodyMedium?.copyWith(
                  color: HeaderPalette.of(header).onSurfaceVariant,
                ),
              ),
            ),
      meta: _concerts.isEmpty || isSelectionMode ? null : _concertsButton(),
      actions: isSelectionMode
          ? null
          : Builder(
              builder: (header) {
                final headerScheme = HeaderPalette.of(header);
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    HeaderCircleButton(
                      tonal: true,
                      icon: isFavoriteArtist
                          ? (mornye ? CupertinoIcons.star_fill : Icons.favorite)
                          : (mornye
                                ? CupertinoIcons.star
                                : Icons.favorite_border),
                      selected: isFavoriteArtist,
                      iconColor: isFavoriteArtist && !mornye
                          ? headerScheme.error
                          : headerScheme.primary,
                      tooltip: isFavoriteArtist
                          ? context.l10n.artistOptionRemoveFromFavorites
                          : context.l10n.artistOptionAddToFavorites,
                      onPressed: () => _toggleFavoriteArtist(context),
                    ),
                    if (hasDiscography && !_isLoadingDiscography)
                      HeaderCircleButton(
                        tonal: true,
                        icon: mornye
                            ? CupertinoIcons.arrow_down
                            : Icons.download_rounded,
                        iconColor: headerScheme.primary,
                        tooltip: context.l10n.discographyDownload,
                        onPressed: () => _showDiscographyOptions(
                          context,
                          colorScheme,
                          albums,
                        ),
                      ),
                  ],
                );
              },
            ),
      appBarActions: isSelectionMode
          ? const []
          : [
              HeaderCircleButton(
                icon: mornye
                    ? CupertinoIcons.square_arrow_up
                    : Icons.open_in_new_rounded,
                tooltip: context.l10n.openInOtherServices,
                onPressed: () => _showShareSheet(context),
              ),
            ],
    );
  }

  /// An upright Material phone: the artist's portrait in a soft shape with
  /// Download Discography in its corner, as the Library's artist page.
  Widget _buildPortraitHeader(
    BuildContext context,
    ColorScheme colorScheme, {
    required List<ArtistAlbum> albums,
    required bool hasDiscography,
    required String? imageUrl,
    required String? headerVideoUrl,
    required String? listenersText,
    required bool isFavoriteArtist,
  }) {
    final l10n = context.l10n;
    final favoriteLabel = isFavoriteArtist
        ? l10n.artistOptionRemoveFromFavorites
        : l10n.artistOptionAddToFavorites;
    final concerts = _concerts.isNotEmpty && !isSelectionMode;
    return CollectionHero(
      kind: HeroPictureKind.portrait,
      title: widget.artistName,
      picture: (context, side) {
        final placeholder = ColoredBox(
          color: colorScheme.surfaceContainerHighest,
          child: Icon(
            Icons.person,
            size: 80,
            color: colorScheme.onSurfaceVariant,
          ),
        );
        final photo = imageUrl == null
            ? placeholder
            : DownloadableCover(
                coverUrl: imageUrl,
                baseName: widget.artistName,
                child: CachedCoverImage(
                  imageUrl: imageUrl,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  memCacheWidth: detailHeaderCoverCacheWidth(context),
                  placeholder: (context, url) =>
                      ColoredBox(color: colorScheme.surfaceContainerHighest),
                  errorWidget: (context, url, error) => placeholder,
                ),
              );
        return headerVideoUrl == null
            ? photo
            : MotionHeaderBanner(videoUrl: headerVideoUrl, fallback: photo);
      },
      meta: listenersText == null && !concerts
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (listenersText != null)
                  Text(
                    listenersText,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (concerts) _concertsButton(),
              ],
            ),
      actions: isSelectionMode
          ? null
          : Builder(
              builder: (context) =>
                  HeroScope.placeOf(context) == HeroPlace.corner
                  ? HeroMainButton(
                      icon: Icons.download_rounded,
                      label: l10n.discographyDownload,
                      onPressed: hasDiscography
                          ? () => _showDiscographyOptions(
                              this.context,
                              colorScheme,
                              albums,
                            )
                          : null,
                    )
                  : HeroActionRow(
                      children: [
                        HeroRowButton(
                          icon: isFavoriteArtist
                              ? Icons.favorite
                              : Icons.favorite_border,
                          label: favoriteLabel,
                          selected: isFavoriteArtist,
                          iconColor: isFavoriteArtist
                              ? colorScheme.error
                              : null,
                          onPressed: () => _toggleFavoriteArtist(this.context),
                        ),
                      ],
                    ),
            ),
      barActions: isSelectionMode
          ? null
          : [
              HeaderToolbarGroup(
                children: [
                  HeaderCircleButton(
                    icon: Icons.open_in_new_rounded,
                    tooltip: l10n.openInOtherServices,
                    onPressed: () => _showShareSheet(context),
                  ),
                  HeaderMoreButton(
                    subject: MenuSubject(
                      title: widget.artistName,
                      art: widget.coverUrl,
                      icon: Icons.person_outline,
                      round: true,
                    ),
                    groups: () => [
                      [
                        ContextMenuAction(
                          icon: isFavoriteArtist
                              ? Icons.favorite
                              : Icons.favorite_border,
                          label: favoriteLabel,
                          onSelected: () => _toggleFavoriteArtist(this.context),
                        ),
                        if (hasDiscography)
                          ContextMenuAction(
                            icon: Icons.checklist,
                            label: l10n.discographySelectAlbums,
                            onSelected: () =>
                                enterSelectionMode(albums.first.id),
                          ),
                      ],
                    ],
                  ),
                ],
              ),
            ],
    );
  }

  /// An upright Material phone turns the albums by hand, newest first.
  Widget _buildAlbumCarousel(BuildContext context, List<ArtistAlbum> albums) {
    final l10n = context.l10n;
    return Column(
      children: [
        CollectionSectionTitle(
          l10n.artistAlbums,
          onShowAll: albums.length > 3 || (_albumsNext?.isNotEmpty ?? false)
              ? () => pushPage<void>(
                  context,
                  (_) => _ArtistAlbumsPage(
                    title: l10n.artistAlbums,
                    albums: _bucket(() => _albumsOnlyBucket),
                    loadingMore: () => _isLoadingMoreAlbums,
                    changes: _albumsChanged,
                    onLoadMore: _requestMoreAlbums,
                    onOpen: _navigateToAlbum,
                    showTypeBadge: false,
                  ),
                )
              : null,
        ),
        SizedBox(height: context.tokens.gapSm),
        AlbumCarousel(
          onFront: (index) {
            if (index > _albumsOnlyBucket.length - 5) _requestMoreAlbums();
          },
          albums: [
            for (final album in albums)
              CarouselAlbum(
                id: album.id,
                title: album.name,
                details: _albumDetails(context, album),
                cover: (context, size) =>
                    _ArtistAlbumCover(album: album, size: size, enabled: false),
                onOpen: () => _navigateToAlbum(album),
                onMenu: () => _showAlbumMenu(context, album, Offset.zero),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildArtistAppBar(
    BuildContext context,
    ColorScheme colorScheme,
    ColorScheme headerScheme, {
    required List<ArtistAlbum> albums,
    required bool hasDiscography,
    required String? imageUrl,
    required bool hasValidImage,
    required String? headerVideoUrl,
    required bool hasMotionBanner,
    required String? listenersText,
    required bool isFavoriteArtist,
  }) {
    final edgeInset = detailHeaderEdgeInset(context);
    const fallbackMotion = AppMotionSpec(
      Duration(milliseconds: 200),
      Curves.linear,
    );
    final titleFade = AppMotion.effects(context, fallbackMotion);
    final titleSlide = materialExpressiveEnabled(context)
        ? AppMotion.spatial(context, fallbackMotion)
        : null;
    final toolbarTitle = ValueListenableBuilder(
      valueListenable: _showTitleInAppBar,
      builder: (_, showTitle, text) {
        final Widget title = AnimatedOpacity(
          duration: titleFade.duration,
          curve: titleFade.curve,
          opacity: showTitle ? 1.0 : 0.0,
          child: text,
        );
        return titleSlide == null
            ? title
            : AnimatedSlide(
                duration: titleSlide.duration,
                curve: titleSlide.curve,
                offset: showTitle ? Offset.zero : const Offset(0, 0.6),
                child: title,
              );
      },
      child: Text(
        widget.artistName,
        style: TextStyle(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w600,
          fontSize: 16,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    // A refreshed page's list passes under the bar, which frosts it.
    final refreshed = materialRefreshedLayout(context);
    final Widget space = FlexibleSpaceBar(
      collapseMode: CollapseMode.none,
      background: Stack(
        fit: StackFit.expand,
        children: [
          if (hasMotionBanner)
            MotionHeaderBanner(
              videoUrl: headerVideoUrl!,
              fallback: hasValidImage
                  ? DownloadableCover(
                      coverUrl: imageUrl,
                      baseName: widget.artistName,
                      child: CachedCoverImage(
                        imageUrl: imageUrl!,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        memCacheWidth: 800,
                        placeholder: (context, url) => Container(
                          color: colorScheme.surfaceContainerHighest,
                        ),
                        errorWidget: (context, url, error) => Container(
                          color: colorScheme.surfaceContainerHighest,
                          child: Icon(
                            Icons.person,
                            size: 80,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : Container(
                      color: colorScheme.surfaceContainerHighest,
                      child: Icon(
                        Icons.person,
                        size: 80,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
            )
          else if (hasValidImage)
            DownloadableCover(
              coverUrl: imageUrl,
              baseName: widget.artistName,
              child: CachedCoverImage(
                imageUrl: imageUrl!,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                memCacheWidth: 800,
                placeholder: (context, url) =>
                    Container(color: colorScheme.surfaceContainerHighest),
                errorWidget: (context, url, error) => Container(
                  color: colorScheme.surfaceContainerHighest,
                  child: Icon(
                    Icons.person,
                    size: 80,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            Container(
              color: colorScheme.surfaceContainerHighest,
              child: Icon(
                Icons.person,
                size: 80,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                // Ends on the page colour, so the list starts with no edge.
                colors: [
                  headerScheme.surface.withValues(alpha: 0),
                  headerScheme.surface.withValues(alpha: 0.35),
                  headerScheme.surface.withValues(alpha: 0.75),
                  colorScheme.surface,
                ],
                stops: const [0.0, 0.5, 0.75, 1.0],
              ),
            ),
          ),
          Positioned(
            left: 16 + edgeInset,
            right: 16 + edgeInset,
            bottom: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_concerts.isNotEmpty && !isSelectionMode) ...[
                  _concertsButton(),
                  const SizedBox(height: 8),
                ],
                Text(
                  widget.artistName,
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: headerScheme.onSurface,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (listenersText != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    listenersText,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: headerScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                // Download Discography is the page's one filled
                // action; Favorite is a round tonal button beside it,
                // as on the collection headers.
                if (!isSelectionMode) ...[
                  const SizedBox(height: 16),
                  // A wide screen keeps the row at a collection header's
                  // Play row width instead of stretching the action.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: materialWideLayout(context)
                          ? 460
                          : double.infinity,
                    ),
                    child: Row(
                      spacing: 8,
                      children: [
                        if (hasDiscography)
                          Expanded(
                            child: HeaderFilledButton(
                              icon: Icons.download_rounded,
                              label: context.l10n.discographyDownload,
                              onPressed: () => _showDiscographyOptions(
                                context,
                                colorScheme,
                                albums,
                              ),
                            ),
                          ),
                        HeaderCircleButton(
                          icon: isFavoriteArtist
                              ? Icons.favorite
                              : Icons.favorite_border,
                          selected: isFavoriteArtist,
                          iconColor: isFavoriteArtist
                              ? headerScheme.error
                              : null,
                          tooltip: isFavoriteArtist
                              ? context.l10n.artistOptionRemoveFromFavorites
                              : context.l10n.artistOptionAddToFavorites,
                          onPressed: () => _toggleFavoriteArtist(context),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      stretchModes: const [StretchMode.zoomBackground],
    );
    final share = HeaderCircleButton(
      icon: Icons.open_in_new_rounded,
      tooltip: context.l10n.openInOtherServices,
      onPressed: () => _showShareSheet(context),
    );
    final designed = hasDiscography ? 420.0 : 380.0;
    return SliverAppBar(
      expandedHeight: refreshed
          ? materialArtistHeaderHeight(
              context,
              designed,
              concerts: _concerts.isNotEmpty && !isSelectionMode,
              listeners: listenersText != null,
              actions: !isSelectionMode,
            )
          : designed,
      pinned: true,
      stretch: true,
      backgroundColor: refreshed ? Colors.transparent : colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: refreshed ? 0 : null,
      title: toolbarTitle,
      flexibleSpace: refreshed ? FrostedBarSpace(child: space) : space,
      leadingWidth: BarBackButton.slotWidth(context),
      // The refreshed bar's back button and actions are the shared tonal
      // circles in the header's colours.
      leading: refreshed
          ? BarBackButton(
              scheme: headerScheme,
              onPressed: () => Navigator.pop(context),
              leavesPage: true,
            )
          : Padding(
              padding: EdgeInsetsDirectional.only(start: edgeInset),
              child: HeaderCircleButton(
                icon: Icons.arrow_back,
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.pop(context),
              ),
            ),
      actionsPadding: EdgeInsetsDirectional.only(end: edgeInset),
      actions: refreshed
          ? barActions(context, [share], scheme: headerScheme)
          : [share],
    );
  }

  Future<void> _shuffleArtist(BuildContext context) async {
    final shuffled = await ref
        .read(musicPlayerControllerProvider)
        .shuffleLibrary(artist: widget.artistName);
    if (shuffled || !context.mounted) return;
    showAppSnackBar(context, content: Text(context.l10n.artistShuffleEmpty));
  }

  void _showShareSheet(BuildContext context) {
    CrossExtensionShareSheet.show(
      context,
      name: widget.artistName,
      artists: '',
      type: 'artist',
      sourceExtensionId: _directMetadataProviderId() ?? '',
    );
  }

  /// Latest Release and Top Songs share one row of equal
  /// columns that scroll sideways together, each snapping to the left edge.
  Widget _buildMornyeDesktopHighlights(
    BuildContext context,
    ColorScheme colorScheme,
    ArtistAlbum? latest,
  ) {
    const rowsPerColumn = 3;
    const rowExtent = 56.0;
    const contentExtent = rowsPerColumn * rowExtent;
    const headingExtent = 44.0;
    final tracks = _topTracks ?? const <Track>[];
    final history = _historySnapshot.pagedHistoryFor(tracks);
    final titleStyle = Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold);
    Widget column({required String? heading, required Widget child}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: headingExtent,
          child: heading == null
              ? null
              : Text(heading, maxLines: 1, style: titleStyle),
        ),
        SizedBox(height: contentExtent, child: child),
      ],
    );
    final releaseColumns = latest == null ? 0 : 1;
    Widget buildColumn(BuildContext context, int slot) {
      if (slot == 0 && latest != null) {
        return column(
          heading: context.l10n.artistLatestRelease,
          child: _buildMornyeLatestRelease(context, latest, contentExtent),
        );
      }
      final start = (slot - releaseColumns) * rowsPerColumn;
      final end = math.min(start + rowsPerColumn, tracks.length);
      return column(
        heading: start == 0 ? context.l10n.artistTopSongs : null,
        child: Column(
          children: [
            for (var index = start; index < end; index++)
              SizedBox(
                height: rowExtent,
                child: _buildPopularTrackItem(
                  index + 1,
                  tracks[index],
                  colorScheme,
                  history(index),
                  compact: true,
                  separated: index < end - 1,
                ),
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = _mornyeHighlightColumn(constraints.maxWidth);
          final step = width + _mornyeHighlightGap;
          const gutter = _mornyeHighlightGap / 2;
          return SizedBox(
            height: headingExtent + contentExtent,
            child: DesktopScrollArrows(
              builder: (context, controller) => ListView.builder(
                key: const ValueKey('artist-highlights'),
                controller: controller,
                scrollDirection: Axis.horizontal,
                physics: _ColumnSnapPhysics(extent: step),
                // A jump to the far end can skip the intervening columns.
                itemExtent: step,
                padding: EdgeInsets.symmetric(
                  horizontal: _mornyeSectionInset - gutter,
                ),
                itemCount:
                    releaseColumns + (tracks.length / rowsPerColumn).ceil(),
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: gutter),
                  child: buildColumn(context, index),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMornyeLatestRelease(
    BuildContext context,
    ArtistAlbum album,
    double extent,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final released = DateTime.tryParse(album.releaseDate);
    final date = released == null
        ? album.releaseDate
        : DateFormat.yMMMd(
            Localizations.localeOf(context).toLanguageTag(),
          ).format(released);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: TvTapTarget(
        behavior: HitTestBehavior.opaque,
        onTap: () => _navigateToAlbum(album),
        child: Row(
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.square(
                    dimension: extent,
                    child: LocalOrNetworkCoverImage(
                      url: album.coverUrl ?? '',
                      placeholder: (_) =>
                          const Icon(CupertinoIcons.square_stack, size: 32),
                    ),
                  ),
                ),
                DesktopCoverHover(borderRadius: BorderRadius.circular(8)),
              ],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (date.isNotEmpty)
                    Text(
                      date,
                      maxLines: 1,
                      style: textTheme.bodySmall?.copyWith(
                        color: secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  Text(
                    album.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyLarge,
                  ),
                  if (album.totalTracks > 0)
                    Text(
                      context.l10n.tracksCount(album.totalTracks),
                      maxLines: 1,
                      style: textTheme.bodyMedium?.copyWith(color: secondary),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPopularSection(BuildContext context, ColorScheme colorScheme) {
    if (_topTracks == null || _topTracks!.isEmpty) {
      return const SizedBox.shrink();
    }

    final tracks = _topTracks!;
    final history = _historySnapshot.pagedHistoryFor(tracks);
    const rowsPerPage = 5;
    // The Material style joins a page's rows into one connected list, 2dp
    // apart; Mornye lists plain rows.
    final joined = materialRefreshedLayout(context);
    final rowGap = joined ? 2.0 : 0.0;
    // Two lines of text, which large type makes taller than the cover.
    final rowHeight = math.max(
      64.0,
      18 + MediaQuery.textScalerOf(context).scale(15) * 3,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // A Material computer's wide pane sets a page as two runs side by side.
        final width = constraints.maxWidth;
        final columns =
            joined && isDesktopPlatform && width >= mediaRowColumnsWidth
            ? 2
            : 1;
        final tracksPerPage = rowsPerPage * columns;
        final pageCount = (tracks.length / tracksPerPage).ceil();
        // Each dot occupies 12 dp and the active dot needs 2 more.
        // For a long list, show progress across the dots that fit.
        final dotCount = math.min(pageCount, ((width - 2) / 12).floor());
        final heading = Text(
          context.l10n.artistPopular,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              // A touch screen's heading sits on the page margin, as its
              // shelves'.
              padding: EdgeInsetsDirectional.fromSTEB(
                joined && isDesktopPlatform ? connectedRunTitleInset : 16,
                24,
                16,
                12,
              ),
              child: joined && isDesktopPlatform && pageCount > 1
                  ? Row(
                      children: [
                        Expanded(child: heading),
                        ValueListenableBuilder<int>(
                          valueListenable: _popularPage,
                          builder: (context, page, _) =>
                              _buildPopularPager(context, page, pageCount),
                        ),
                      ],
                    )
                  : heading,
            ),
            SizedBox(
              height: rowsPerPage * rowHeight + (rowsPerPage - 1) * rowGap,
              child: PageView.builder(
                controller: _popularPageController,
                itemCount: pageCount,
                onPageChanged: (page) => _popularPage.value = page,
                itemBuilder: (context, pageIndex) {
                  final startIndex = pageIndex * tracksPerPage;
                  final endIndex = (startIndex + tracksPerPage).clamp(
                    0,
                    tracks.length,
                  );
                  // One connected run of the songs from [from] up to [to].
                  Widget run(int from, int to) => Column(
                    children: [
                      for (var index = from; index < to; index++)
                        _buildPopularTrackItem(
                          index + 1,
                          tracks[index],
                          colorScheme,
                          history(index),
                          first: index == from,
                          last: index == to - 1,
                        ),
                    ],
                  );
                  if (columns == 1) return run(startIndex, endIndex);
                  final split = math.min(startIndex + rowsPerPage, endIndex);
                  return MediaRowColumns.halves(width, [
                    run(startIndex, split),
                    run(split, endIndex),
                  ]);
                },
              ),
            ),
            if (dotCount > 1)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ValueListenableBuilder<int>(
                    valueListenable: _popularPage,
                    builder: (context, page, _) {
                      final active = (page * (dotCount - 1) / (pageCount - 1))
                          .round();
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(dotCount, (index) {
                          final isActive = active == index;
                          return Container(
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: isActive ? 8 : 6,
                            height: isActive ? 8 : 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isActive
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant.withValues(
                                      alpha: 0.3,
                                    ),
                            ),
                          );
                        }),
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

  /// A mouse cannot swipe the Popular pages on a Material computer, so two
  /// arrows at the heading's end step them; over the rows they would cover
  /// a row's actions.
  Widget _buildPopularPager(BuildContext context, int shown, int pageCount) {
    final l10n = context.l10n;
    final page = shown.clamp(0, pageCount - 1);
    void step(int direction) {
      // From where the pages stand now, so a click during a step still lands
      // on a whole page.
      final from = _popularPageController.hasClients
          ? _popularPageController.page ?? page.toDouble()
          : page.toDouble();
      final target = (direction > 0 ? from.floor() + 1 : from.ceil() - 1).clamp(
        0,
        pageCount - 1,
      );
      final motion = AppMotion.surface(context);
      if (motion.duration == Duration.zero) {
        _popularPageController.jumpToPage(target);
        return;
      }
      _popularPageController.animateToPage(
        target,
        duration: motion.duration,
        curve: motion.curve,
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          tooltip: l10n.desktopScrollBack,
          onPressed: page > 0 ? () => step(-1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: l10n.desktopScrollForward,
          onPressed: page < pageCount - 1 ? () => step(1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }

  Widget _buildPopularTrackItem(
    int rank,
    Track track,
    ColorScheme colorScheme,
    ProviderListenable<bool> history, {
    bool compact = false,
    bool separated = true,
    bool first = false,
    bool last = false,
  }) {
    // A filled row of a connected list in the Material style; Mornye rows
    // are plain.
    final joined = materialRefreshedLayout(context) && !compact;
    final materialPhone = !context.isMornye && !isDesktopPlatform;
    return Consumer(
      builder: (context, ref, child) {
        final isInHistory = ref.watch(history);
        final isQueued = ref.watch(
          downloadQueueLookupProvider.select(
            (lookup) => lookup.byTrackId.containsKey(track.id),
          ),
        );

        final showLocalLibraryIndicator = ref.watch(
          settingsProvider.select(
            (s) => s.localLibraryEnabled && s.localLibraryShowDuplicates,
          ),
        );
        final isInLocalLibrary = showLocalLibraryIndicator
            ? ref.watch(
                localLibraryProvider.select(
                  (state) => state.existsInLibrary(
                    isrc: track.isrc,
                    trackName: track.name,
                    artistName: track.artistName,
                  ),
                ),
              )
            : false;

        final row = DesktopContextMenuRegion(
          onContextMenu: (position) =>
              TrackCollectionQuickActions.showTrackOptionsSheet(
                context,
                ref,
                track,
                position: position,
                hasLocalPlaybackCandidate: isInHistory || isInLocalLibrary,
                // The cover saves on a long press; a Material computer
                // offers it here too.
                onSaveCover:
                    context.isMornye || track.coverUrl?.isNotEmpty != true
                    ? null
                    : () => saveCoverArt(
                        context,
                        ref,
                        coverUrl: track.coverUrl,
                        baseName: '${track.artistName} - ${track.name}',
                      ),
              ),
          child: RowActionHost(
            child: InkWell(
              onTap: () => _handlePopularTrackTap(
                track,
                isQueued: isQueued,
                isInHistory: isInHistory,
                isInLocalLibrary: isInLocalLibrary,
              ),
              onLongPress: () =>
                  TrackCollectionQuickActions.showTrackOptionsSheet(
                    context,
                    ref,
                    track,
                    held: true,
                    hasLocalPlaybackCandidate: isInHistory || isInLocalLibrary,
                  ),
              child: Padding(
                padding: compact
                    ? const EdgeInsets.symmetric(vertical: 4)
                    : joined
                    ? const EdgeInsetsDirectional.fromSTEB(12, 8, 6, 8)
                    : EdgeInsetsDirectional.fromSTEB(
                        context.isMornye ? 20 : 16,
                        8,
                        materialPhone ? 4 : 10,
                        8,
                      ),
                child: Row(
                  children: [
                    // A Material phone leaves the rank to the order.
                    if (!context.isMornye && !materialPhone) ...[
                      SizedBox(
                        width: 24,
                        child: Text(
                          '$rank',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    track.coverUrl != null
                        ? DownloadableCover(
                            coverUrl: track.coverUrl,
                            baseName: '${track.artistName} - ${track.name}',
                            child: CachedCoverImage(
                              imageUrl: track.coverUrl!,
                              width: 48,
                              height: 48,
                              borderRadius: BorderRadius.circular(
                                materialPhone ? context.tokens.radiusThumb : 4,
                              ),
                              placeholder: (context, url) => ShimmerLoading(
                                child: Container(
                                  width: 48,
                                  height: 48,
                                  color: colorScheme.surfaceContainerHighest,
                                ),
                              ),
                              errorWidget: (context, url, error) => Container(
                                width: 48,
                                height: 48,
                                color: colorScheme.surfaceContainerHighest,
                                child: Icon(
                                  Icons.music_note,
                                  color: colorScheme.onSurfaceVariant,
                                  size: 24,
                                ),
                              ),
                            ),
                          )
                        : Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              borderRadius: materialPhone
                                  ? context.tokens.borderRadiusThumb
                                  : null,
                            ),
                            child: Icon(
                              Icons.music_note,
                              color: colorScheme.onSurfaceVariant,
                              size: 24,
                            ),
                          ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.name,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  fontSize: compact
                                      ? 14
                                      : context.isMornye
                                      ? 17
                                      : materialPhone
                                      ? 16
                                      : null,
                                  fontWeight: context.isMornye
                                      ? FontWeight.w400
                                      : FontWeight.w500,
                                ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (track.albumName.isNotEmpty ||
                              isInLocalLibrary ||
                              isInHistory)
                            Row(
                              children: [
                                if (track.albumName.isNotEmpty)
                                  Expanded(
                                    child: ClickableAlbumName(
                                      albumName: track.albumName,
                                      albumId: track.albumId,
                                      artistName: track.artistName,
                                      coverUrl: track.coverUrl,
                                      extensionId: widget.extensionId,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                            fontSize: compact
                                                ? 13
                                                : context.isMornye
                                                ? 15
                                                : materialPhone
                                                ? 14
                                                : null,
                                          ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                if (isInLocalLibrary || isInHistory) ...[
                                  if (track.albumName.isNotEmpty)
                                    const SizedBox(width: 6),
                                  const InLibraryBadge(),
                                ],
                              ],
                            ),
                        ],
                      ),
                    ),
                    RowActionReveal(
                      child: TrackCollectionQuickActions(
                        track: track,
                        hasLocalPlaybackCandidate:
                            isInHistory || isInLocalLibrary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        if (joined) {
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, last ? 0 : 2),
            child: ConnectedRowBox(
              child: Material(
                color: settingsGroupColor(context),
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: connectedRowRadius(
                    context,
                    first: first,
                    last: last,
                  ),
                ),
                child: row,
              ),
            ),
          );
        }
        if (!context.isMornye || !separated) return row;
        return Stack(
          children: [
            row,
            PositionedDirectional(
              start: compact ? 60 : 80,
              end: compact ? 0 : 20,
              bottom: 0,
              child: Divider(
                height: 1,
                thickness: 0.5,
                color: Colors.white.withValues(alpha: 0.12),
              ),
            ),
          ],
        );
      },
    );
  }

  void _handlePopularTrackTap(
    Track track, {
    required bool isQueued,
    required bool isInHistory,
    required bool isInLocalLibrary,
  }) async {
    if (isQueued) return;

    final settings = ref.read(settingsProvider);
    if (settings.allowQualityVariants && (isInHistory || isInLocalLibrary)) {
      _downloadTrack(track);
      return;
    }

    final playedLocal = await playLocalIfAvailable(context, ref, track);
    if (playedLocal) {
      return;
    }

    _downloadTrack(track);
  }

  void _downloadTrack(Track track) {
    final settings = ref.read(settingsProvider);
    ref.read(settingsProvider.notifier).setHasSearchedBefore();

    void enqueue(String service, {String? quality}) {
      ref
          .read(downloadQueueProvider.notifier)
          .addToQueue(track, service, qualityOverride: quality);
      showAddedToQueueSnackBar(context, track.name);
    }

    if (settings.askQualityBeforeDownload || settings.allowQualityVariants) {
      DownloadServicePicker.show(
        context,
        recommendedService: _recommendedDownloadService(),
        onSelect: (quality, service) {
          if (!mounted) return;
          enqueue(service, quality: quality);
        },
      );
      return;
    }

    final extensionState = ref.read(extensionProvider);
    final service = resolveEffectiveDownloadService(
      settings.defaultService,
      extensionState,
    );
    if (service.isEmpty) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.extensionsNoDownloadProvider),
      );
      return;
    }
    enqueue(service);
  }

  Widget _buildAlbumSection(
    BuildContext context,
    String title,
    List<ArtistAlbum> albums,
    ColorScheme colorScheme, {
    required bool showTiles,
    required List<ArtistAlbum> Function() listing,
    bool showTypeBadge = false,
  }) {
    void showAll() => pushPage<void>(
      context,
      (_) => _ArtistAlbumsPage(
        title: title,
        albums: listing,
        loadingMore: () => _isLoadingMoreAlbums,
        changes: _albumsChanged,
        onLoadMore: _requestMoreAlbums,
        onOpen: _navigateToAlbum,
        showTypeBadge: showTypeBadge,
      ),
    );
    if (isDesktopPlatform && context.isMornye) {
      // Four covers to the pane's width: two line up under each highlight
      // column above.
      return LayoutBuilder(
        builder: (context, constraints) {
          final column = _mornyeHighlightColumn(constraints.maxWidth);
          final tile = (column - _mornyeHighlightGap) / 2;
          return _albumShelf(
            context,
            title,
            albums,
            colorScheme,
            label: title,
            showTiles: showTiles,
            onShowAll: showAll,
            showTypeBadge: showTypeBadge,
            tileSize: tile,
            sectionHeight:
                tile +
                artistAlbumSectionHeight(context) -
                artistAlbumTileSize(context),
            headingStyle: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            headingPadding: EdgeInsets.fromLTRB(
              _mornyeSectionInset,
              28,
              _mornyeSectionInset,
              12,
            ),
            listPadding: _mornyeSectionInset - 4,
          );
        },
      );
    }
    if (!context.isMornye && !isDesktopPlatform) {
      // A Material phone shelf: 148 dp covers 12 dp apart under a heading
      // with no count, 32 dp below the section above.
      const tile = 148.0;
      return _albumShelf(
        context,
        title,
        albums,
        colorScheme,
        label: title,
        showTiles: showTiles,
        onShowAll: showAll,
        showTypeBadge: showTypeBadge,
        tileSize: tile,
        sectionHeight:
            tile +
            artistAlbumSectionHeight(context) -
            artistAlbumTileSize(context),
        headingStyle: Theme.of(context).textTheme.titleLarge,
        // The heading row is a 48 dp target, which adds the rest.
        headingPadding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        listPadding: 16 - _materialShelfGap / 2,
      );
    }
    return _albumShelf(
      context,
      '$title (${albums.length})',
      albums,
      colorScheme,
      label: title,
      showTiles: showTiles,
      onShowAll: showAll,
      showTypeBadge: showTypeBadge,
      tileSize: artistAlbumTileSize(context),
      sectionHeight: artistAlbumSectionHeight(context),
      headingStyle: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
      headingPadding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
      listPadding: 12,
    );
  }

  Widget _albumShelf(
    BuildContext context,
    String title,
    List<ArtistAlbum> albums,
    ColorScheme colorScheme, {
    required String label,
    required bool showTiles,
    required VoidCallback onShowAll,
    required bool showTypeBadge,
    required double tileSize,
    required double sectionHeight,
    required TextStyle? headingStyle,
    required EdgeInsets headingPadding,
    required double listPadding,
  }) {
    final materialPhone = !context.isMornye && !isDesktopPlatform;
    final gap = materialPhone ? _materialShelfGap : 8.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final heading = Text(title, style: headingStyle);
            final overflows =
                albums.length * (tileSize + gap) + listPadding * 2 >
                constraints.maxWidth;
            final offersAll =
                !isSelectionMode &&
                (overflows || (_albumsNext?.isNotEmpty ?? false));
            return Padding(
              padding: headingPadding,
              child: !offersAll
                  // A Material phone heading keeps one height either way.
                  ? materialPhone
                        ? ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: heading,
                            ),
                          )
                        : heading
                  // A chevron after the title opens the whole list.
                  : context.isMornye || materialPhone
                  ? Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _AlbumShelfChevronHeading(
                        label: label,
                        onTap: onShowAll,
                        child: heading,
                      ),
                    )
                  : Row(
                      children: [
                        Expanded(child: heading),
                        ExpressiveButton(
                          text: true,
                          onPressed: onShowAll,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            context.l10n.searchShowAll,
                            semanticsLabel: context.l10n.searchShowAllCategory(
                              label,
                            ),
                          ),
                        ),
                      ],
                    ),
            );
          },
        ),
        if (!showTiles)
          SizedBox(height: sectionHeight)
        else
          NotificationListener<ScrollNotification>(
            onNotification: _onAlbumsScroll,
            child: SizedBox(
              height: sectionHeight,
              child: DesktopListScope(
                onSelectAll: () =>
                    selectAll(_selectableAlbums.map((album) => album.id)),
                onClearSelection: showsSelectionBar ? exitSelectionMode : null,
                child: DesktopScrollArrows(
                  builder: (context, controller) => ListView.builder(
                    controller: controller,
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: listPadding),
                    itemCount: albums.length,
                    itemBuilder: (context, index) {
                      final album = albums[index];
                      return KeyedSubtree(
                        key: ValueKey(album.id),
                        child: _buildAlbumCard(
                          context,
                          album,
                          colorScheme,
                          sectionAlbums: albums,
                          tileSize: tileSize,
                          sectionHeight: sectionHeight,
                          showTypeBadge: showTypeBadge,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAlbumCard(
    BuildContext context,
    ArtistAlbum album,
    ColorScheme colorScheme, {
    required List<ArtistAlbum> sectionAlbums,
    required double tileSize,
    required double sectionHeight,
    bool showTypeBadge = false,
  }) {
    final isSelected = selectedIds.contains(album.id);

    return DesktopContextMenuRegion(
      onContextMenu: (position) => showSelectionMenu(
        album.id,
        () => _showAlbumMenu(context, album, position),
      ),
      child: _buildAlbumCardBody(
        context,
        album,
        colorScheme,
        sectionAlbums: sectionAlbums,
        isSelected: isSelected,
        tileSize: tileSize,
        sectionHeight: sectionHeight,
        showTypeBadge: showTypeBadge,
      ),
    );
  }

  /// The desktop menu of an album card: open it, or act on the selection
  /// the album joins, as the selection bar does.
  Future<bool> _showAlbumMenu(
    BuildContext context,
    ArtistAlbum album,
    Offset position,
  ) {
    final l10n = context.l10n;
    final selected = [
      for (final candidate in _selectableAlbums)
        if (selectedIds.contains(candidate.id)) candidate,
    ];
    if (selected.isEmpty) selected.add(album);
    return showContextMenu(
      context,
      position: position,
      title: selected.length == 1 ? selected.first.name : null,
      subject: MenuSubject(
        title: selected.length == 1
            ? selected.first.name
            : l10n.selectionSelected(selected.length),
        subtitle: selected.length == 1 ? selected.first.artists : null,
        arts: [for (final one in selected.take(3)) ?one.coverUrl],
        icon: Icons.album_outlined,
      ),
      groups: [
        [
          if (selected.length == 1)
            ContextMenuAction(
              icon: Icons.open_in_new,
              label: l10n.desktopMenuOpen,
              onSelected: () {
                exitSelectionMode();
                _navigateToAlbum(album);
              },
            ),
          if (!showsSelectionBar)
            ContextMenuAction(
              icon: Icons.checklist,
              label: l10n.discographySelectAlbums,
              onSelected: () => enterSelectionMode(album.id),
            ),
          ContextMenuAction(
            icon: Icons.playlist_add,
            label: l10n.collectionAddToPlaylist,
            kind: MenuKind.addToPlaylist,
            onSelected: _isFetchingDiscography
                ? null
                : () {
                    exitSelectionMode();
                    _fetchAndQueueAlbums(
                      selected,
                      ref.read(settingsProvider).defaultService,
                      null,
                      addToPlaylist: true,
                    );
                  },
          ),
          ContextMenuAction(
            icon: Icons.download,
            label: l10n.discographyDownloadSelected,
            kind: MenuKind.download,
            onSelected: () => _downloadSelectedAlbums(this.context, selected),
          ),
        ],
      ],
    );
  }

  Widget _buildAlbumCardBody(
    BuildContext context,
    ArtistAlbum album,
    ColorScheme colorScheme, {
    required List<ArtistAlbum> sectionAlbums,
    required bool isSelected,
    required double tileSize,
    required double sectionHeight,
    required bool showTypeBadge,
  }) {
    final selectionTint = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.linear),
    );
    void onTap() {
      final kind = isDesktopPlatform
          ? desktopClickKind()
          : DesktopClick.replace;
      if (isDesktopPlatform &&
          (isSelectionMode || kind != DesktopClick.replace)) {
        applyDesktopClick(
          album.id,
          kind == DesktopClick.replace ? DesktopClick.toggle : kind,
          kind == DesktopClick.extend
              ? sectionAlbums.map((album) => album.id).toList()
              : const [],
        );
      } else if (isSelectionMode) {
        toggleSelection(album.id);
      } else {
        _navigateToAlbum(album);
      }
    }

    void onLongPress() {
      if (!isSelectionMode) {
        enterSelectionMode(album.id);
      }
    }

    final tile = _buildAlbumCardTile(
      context,
      album,
      colorScheme,
      isSelected: isSelected,
      tileSize: tileSize,
      sectionHeight: sectionHeight,
      showTypeBadge: showTypeBadge,
      selectionTint: selectionTint,
    );

    return Semantics(
      button: true,
      selected: isSelectionMode && isSelected,
      label: showsSelectionBar
          ? context.l10n.a11ySelectAlbum(album.name)
          : context.l10n.a11yOpenAlbum(album.name),
      // A phone's tile gives under a press, as Home's shelf tiles do.
      child: PhonePressable(
        builder: (context, pressed) => pressed == null
            ? TvTapTarget(onTap: onTap, onLongPress: onLongPress, child: tile)
            : ShelfTileInk(
                onTap: onTap,
                onLongPress: onLongPress,
                onHighlightChanged: pressed,
                borderRadius: BorderRadius.circular(_albumCoverRadius(context)),
                child: tile,
              ),
      ),
    );
  }

  Widget _buildAlbumCardTile(
    BuildContext context,
    ArtistAlbum album,
    ColorScheme colorScheme, {
    required bool isSelected,
    required double tileSize,
    required double sectionHeight,
    required bool showTypeBadge,
    required AppMotionSpec selectionTint,
  }) {
    return Container(
      width: tileSize,
      height: sectionHeight,
      margin: EdgeInsets.symmetric(
        horizontal: _isMaterialPhone(context) ? _materialShelfGap / 2 : 4,
      ),
      child: MornyeZoomSource(
        radius: _albumCoverRadius(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox.square(
              dimension: tileSize,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _ArtistAlbumCover(
                    album: album,
                    size: tileSize,
                    enabled: !isSelectionMode,
                  ),
                  DesktopCoverHover(
                    borderRadius: BorderRadius.circular(
                      _albumCoverRadius(context),
                    ),
                  ),
                  if (isSelected || showsSelectionBar)
                    Positioned.fill(
                      child: AnimatedContainer(
                        duration: selectionTint.duration,
                        curve: selectionTint.curve,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            _albumCoverRadius(context),
                          ),
                          color: isSelected
                              ? colorScheme.primary.withValues(alpha: 0.3)
                              : Colors.black.withValues(alpha: 0.1),
                          border: isSelected
                              ? Border.all(color: colorScheme.primary, width: 3)
                              : null,
                        ),
                      ),
                    ),
                  if (showsSelectionBar || materialRefreshedLayout(context))
                    PositionedDirectional(
                      top: 8,
                      end: 8,
                      child: SelectionCheckSwap(
                        shown: showsSelectionBar,
                        size: 28,
                        check: AnimatedSelectionCheckbox(
                          selected: isSelected,
                          colorScheme: colorScheme,
                          size: 28,
                          unselectedColor: colorScheme.surface.withValues(
                            alpha: 0.9,
                          ),
                        ),
                      ),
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
        ),
      ),
    );
  }

  Future<void> _navigateToAlbum(ArtistAlbum album) async {
    final card = takeTappedCard();
    if (_savedCopy && await _openLibraryAlbum(album, card)) return;
    if (!mounted) return;
    ref.read(settingsProvider.notifier).setHasSearchedBefore();

    if (album.providerId != null && album.providerId!.isNotEmpty) {
      pushCardPage<void>(
        context,
        (context) => ExtensionAlbumScreen(
          extensionId: album.providerId!,
          albumId: album.id,
          albumName: album.name,
          coverUrl: album.coverUrl,
          initialAlbumType: album.albumType,
          initialTotalTracks: album.totalTracks,
        ),
        card: card,
      );
    } else {
      pushCardPage<void>(
        context,
        (context) => AlbumScreen(
          albumId: album.id,
          albumName: album.name,
          coverUrl: album.coverUrl,
        ),
        card: card,
      );
    }
  }
}
