part of 'home_tab.dart';

extension _HomeTabExploreUI on _HomeTabState {
  /// The width a feed card takes in its shelf, its gap included. Plain
  /// Material phone shelves use a larger cover with a wider gap.
  double _feedCardExtent(BuildContext context) => _plainSearchRows(context)
      ? _feedCoverSize(context) + _plainShelfGap
      : _exploreCardSize(context);

  double _feedCoverSize(BuildContext context) {
    if (!_plainSearchRows(context)) return _exploreCoverSize(context);
    final textScale = effectiveTextScale(context);
    // A computer's covers match its Home shelves.
    final cover = isDesktopPlatform
        ? _homeDesktopShelfCoverSize
        : _plainShelfCover;
    final size = cover * (1 + (textScale - 1) * 0.12);
    // A landscape phone is short: one shelf must not fill the screen.
    final heightCap = MediaQuery.heightOf(context) * 0.24;
    return size < heightCap ? size : heightCap;
  }

  double _feedShelfHeight(BuildContext context) {
    if (!_plainSearchRows(context)) return _exploreSectionHeight(context);
    final scaler = MediaQuery.textScalerOf(context);
    // The cover, a gap, the title and the artist lines.
    return _feedCoverSize(context) + 8 + scaler.scale(20) + scaler.scale(16);
  }

  List<Widget> _buildExploreSections(
    List<ExploreSection> sections,
    ColorScheme colorScheme,
  ) {
    return [
      SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          if (index < sections.length) {
            final section = sections[index];
            return KeyedSubtree(
              key: ValueKey('explore-section-${section.uri}-${section.title}'),
              child: _buildExploreSection(
                section,
                colorScheme,
                first: index == 0,
              ),
            );
          }

          return const SizedBox(height: 24);
        }, childCount: sections.length + 1),
      ),
    ];
  }

  Widget _buildExploreSection(
    ExploreSection section,
    ColorScheme colorScheme, {
    bool first = false,
  }) {
    if (section.isFeatured) {
      return ExploreFeaturedSection(
        section: section,
        onItemTap: _navigateToExploreItem,
        first: first,
      );
    }
    final sectionHeight = _feedShelfHeight(context);
    final isTablet = _usesTabletSizes(context);
    if (section.isQuickPicks) {
      return _buildQuickPicksSection(section, colorScheme, first: first);
    }
    final plain = _plainSearchRows(context);

    // Titles and the first card line up with the centered column on tablets;
    // the carousel itself still scrolls edge to edge.
    final edge = searchSectionEdge(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: plain
              ? EdgeInsetsDirectional.fromSTEB(
                  edge + _plainHeadingInset,
                  first ? 16 : _plainSectionGap,
                  edge,
                  _plainHeadingGap,
                )
              : EdgeInsets.fromLTRB(edge, 20, edge, 12),
          child: Text(
            section.title,
            style: plain
                ? _plainHeadingStyle(context)
                : Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontSize: isTablet ? 20 : null,
                    fontWeight: FontWeight.bold,
                  ),
          ),
        ),
        SizedBox(
          height: sectionHeight,
          child: DesktopScrollArrows(
            builder: (context, controller) => ListView.builder(
              controller: controller,
              scrollDirection: Axis.horizontal,
              itemExtent: _feedCardExtent(context),
              // Each card holds half the gap on either side.
              padding: EdgeInsets.symmetric(
                horizontal: edge - (plain ? _plainShelfGap / 2 : 6),
              ),
              itemCount: section.items.length,
              itemBuilder: (context, index) {
                final item = section.items[index];
                return StaggeredListItem(
                  key: ValueKey(
                    'explore-item-${item.type}-${item.id}-${item.uri}',
                  ),
                  index: index,
                  staggerDelay: const Duration(milliseconds: 50),
                  child: Builder(
                    builder: (itemContext) =>
                        _buildExploreItem(itemContext, item, colorScheme),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  /// Skeleton mirroring [_buildExploreSection]'s album cards or artist
  /// circles while the home feed loads. Wrap in
  /// [ShimmerLoading] for the sweep effect.
  Widget _buildExploreSectionSkeleton({required bool isArtist}) {
    final plain = _plainSearchRows(context);
    // The loading feed is an album shelf, then an artist shelf.
    final first = !isArtist;
    final cardSize = _feedCardExtent(context);
    final coverSize = _feedCoverSize(context);
    final edge = searchSectionEdge(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: plain
              ? EdgeInsetsDirectional.fromSTEB(
                  edge + _plainHeadingInset,
                  first ? 16 : _plainSectionGap,
                  edge,
                  _plainHeadingGap,
                )
              : EdgeInsets.fromLTRB(edge, 20, edge, 12),
          child: const SkeletonBox(width: 140, height: 20, borderRadius: 4),
        ),
        SizedBox(
          height: _feedShelfHeight(context),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemExtent: cardSize,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(
              horizontal: edge - (plain ? _plainShelfGap / 2 : 6),
            ),
            itemCount: 6,
            itemBuilder: (context, index) => SizedBox(
              width: cardSize,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: plain ? _plainShelfGap / 2 : 6,
                ),
                child: Column(
                  crossAxisAlignment: isArtist
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(
                      width: coverSize,
                      height: coverSize,
                      borderRadius: isArtist
                          ? coverSize / 2
                          : plain
                          ? _plainShelfCoverRadius
                          : 10,
                    ),
                    const SizedBox(height: 8),
                    SkeletonBox(
                      width: cardSize * (isArtist ? 0.6 : 0.85),
                      height: 14,
                      borderRadius: 4,
                    ),
                    if (!isArtist) ...[
                      const SizedBox(height: 6),
                      SkeletonBox(
                        width: cardSize * 0.5,
                        height: 12,
                        borderRadius: 4,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickPicksSection(
    ExploreSection section,
    ColorScheme colorScheme, {
    bool first = false,
  }) {
    const itemsPerPage = 5;
    final totalPages = (section.items.length / itemsPerPage).ceil();

    // Same column as the other sections' titles on tablets and desktop.
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: homeContentInset(context)),
      child: _QuickPicksPageView(
        section: section,
        colorScheme: colorScheme,
        itemsPerPage: itemsPerPage,
        totalPages: totalPages,
        onItemTap: _navigateToExploreItem,
        onItemMenu: _showTrackBottomSheet,
        onItemContextMenu: (item, itemContext, position) =>
            _showExploreItemMenu(
              item,
              itemContext,
              position,
              baseName: '${item.artists} - ${item.name}',
            ),
        first: first,
      ),
    );
  }

  Widget _buildExploreItem(
    BuildContext itemContext,
    ExploreItem item,
    ColorScheme colorScheme,
  ) {
    final isArtist = item.type == 'artist';
    final plain = _plainSearchRows(context);
    // Material captions keep the phone's sizes, as Home's shelves do.
    final isTablet = _usesTabletSizes(context) && !plain;
    final cardSize = _feedCardExtent(context);
    final coverSize = _feedCoverSize(context);
    final iconSize = cardSize * 0.3;
    final coverRadius = BorderRadius.circular(
      isArtist
          ? coverSize / 2
          : plain
          ? _plainShelfCoverRadius
          : 10,
    );

    final l10n = context.l10n;
    final typeLabel = switch (item.type) {
      'track' => l10n.recentTypeSong,
      'album' => l10n.recentTypeAlbum,
      'playlist' => l10n.recentTypePlaylist,
      'artist' => l10n.recentTypeArtist,
      _ => item.type,
    };
    final tile = Semantics(
      button: true,
      label: l10n.a11yOpenItem(typeLabel, item.name),
      // A feed card gives under the finger, as Home's own shelves do.
      child: PhonePressGive(
        child: TvTapTarget(
          onTap: () => _navigateToExploreItem(
            item,
            itemContext,
            previewCacheWidth: CachedCoverImage.cacheExtentForLogicalSize(
              itemContext,
              coverSize,
            ),
          ),
          child: SizedBox(
            width: cardSize,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: plain ? _plainShelfGap / 2 : 6,
              ),
              child: MornyeZoomSource(
                radius: 10,
                child: Column(
                  crossAxisAlignment: isArtist
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    DownloadableCover(
                      coverUrl: item.coverUrl,
                      baseName: item.artists.isEmpty
                          ? item.name
                          : '${item.artists} - ${item.name}',
                      child: Stack(
                        children: [
                          ClipRRect(
                            borderRadius: coverRadius,
                            child:
                                item.coverUrl != null &&
                                    item.coverUrl!.isNotEmpty
                                ? CachedCoverImage(
                                    imageUrl: item.coverUrl!,
                                    width: coverSize,
                                    height: coverSize,
                                    fit: BoxFit.cover,
                                    placeholder: (context, url) =>
                                        ShimmerLoading(
                                          child: Container(
                                            width: coverSize,
                                            height: coverSize,
                                            color: colorScheme
                                                .surfaceContainerHighest,
                                          ),
                                        ),
                                    errorWidget: (context, url, error) =>
                                        Container(
                                          width: coverSize,
                                          height: coverSize,
                                          color: colorScheme
                                              .surfaceContainerHighest,
                                          child: Icon(
                                            _getIconForType(item.type),
                                            color: colorScheme.onSurfaceVariant,
                                            size: iconSize,
                                          ),
                                        ),
                                  )
                                : Container(
                                    width: coverSize,
                                    height: coverSize,
                                    color: colorScheme.surfaceContainerHighest,
                                    child: Icon(
                                      _getIconForType(item.type),
                                      color: colorScheme.onSurfaceVariant,
                                      size: iconSize,
                                    ),
                                  ),
                          ),
                          DesktopCoverHover(borderRadius: coverRadius),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    ExplicitTrackTitle(
                      title: item.name,
                      explicit: item.explicit == true,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: isArtist ? TextAlign.center : TextAlign.start,
                      style:
                          (isTablet
                                  ? Theme.of(context).textTheme.titleMedium
                                  : Theme.of(context).textTheme.bodyMedium)
                              ?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: colorScheme.onSurface,
                              ),
                    ),
                    if (item.artists.isNotEmpty && !isArtist)
                      ClickableArtistName(
                        artistName: item.artists,
                        coverUrl: item.coverUrl,
                        extensionId: item.providerId,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: isTablet ? 14 : 12,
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
    if (!isDesktopPlatform || context.isMornye) return tile;
    return DesktopContextMenuRegion(
      onContextMenu: (position) => _showExploreItemMenu(
        item,
        itemContext,
        position,
        baseName: item.artists.isEmpty
            ? item.name
            : '${item.artists} - ${item.name}',
        previewCacheWidth: CachedCoverImage.cacheExtentForLogicalSize(
          itemContext,
          coverSize,
        ),
      ),
      child: tile,
    );
  }

  /// A computer's menu for a feed item at the pointer: what a click opens,
  /// with Save Cover Art, the long press on its cover.
  void _showExploreItemMenu(
    ExploreItem item,
    BuildContext itemContext,
    Offset position, {
    required String baseName,
    int? previewCacheWidth,
  }) {
    final saveCover = item.coverUrl?.isNotEmpty == true
        ? () => saveCoverArt(
            itemContext,
            ref,
            coverUrl: item.coverUrl,
            baseName: baseName,
          )
        : null;
    if (item.type == 'track') {
      _showTrackBottomSheet(
        item,
        itemContext,
        previewCacheWidth: previewCacheWidth,
        position: position,
        onSaveCover: saveCover,
      );
      return;
    }
    showContextMenu(
      itemContext,
      position: position,
      groups: _openMenuGroups(
        itemContext,
        onOpen: () => _navigateToExploreItem(
          item,
          itemContext,
          previewCacheWidth: previewCacheWidth,
        ),
        onSaveCover: saveCover,
      ),
    );
  }

  IconData _getIconForType(String type) {
    switch (type) {
      case 'track':
        return Icons.music_note;
      case 'album':
        return Icons.album;
      case 'playlist':
        return Icons.playlist_play;
      case 'artist':
        return Icons.person;
      case 'station':
        return Icons.radio;
      default:
        return Icons.music_note;
    }
  }

  String? _providerIdForExploreItem(ExploreItem item) {
    final itemProviderId = item.providerId?.trim();
    if (itemProviderId != null && itemProviderId.isNotEmpty) {
      return itemProviderId;
    }

    final feedProviderId = ref.read(exploreProvider).providerId?.trim();
    if (feedProviderId != null && feedProviderId.isNotEmpty) {
      return feedProviderId;
    }

    return null;
  }

  void _showMissingExploreProviderMessage() {
    showAppSnackBar(
      context,
      content: Text(context.l10n.extensionsNoHomeFeedExtensions),
    );
  }

  void _navigateToExploreItem(
    ExploreItem item,
    BuildContext itemContext, {
    int? previewCacheWidth,
  }) async {
    final extensionId = _providerIdForExploreItem(item);

    switch (item.type) {
      case 'track':
        _showTrackBottomSheet(
          item,
          itemContext,
          previewCacheWidth: previewCacheWidth,
        );
        return;
      case 'album':
        if (extensionId == null) {
          _showMissingExploreProviderMessage();
          return;
        }
        pushCardPage<void>(
          context,
          (context) => ExtensionAlbumScreen(
            extensionId: extensionId,
            albumId: item.id,
            albumName: item.name,
            coverUrl: item.coverUrl,
            previewCacheWidth: previewCacheWidth,
          ),
        );
        return;
      case 'playlist':
        if (extensionId == null) {
          _showMissingExploreProviderMessage();
          return;
        }
        pushCardPage<void>(
          context,
          (context) => ExtensionPlaylistScreen(
            extensionId: extensionId,
            playlistId: item.id,
            playlistName: item.name,
            coverUrl: item.coverUrl,
          ),
        );
        return;
      case 'artist':
        if (extensionId == null) {
          _showMissingExploreProviderMessage();
          return;
        }
        pushPage<void>(
          context,
          (context) => ExtensionArtistScreen(
            extensionId: extensionId,
            artistId: item.id,
            artistName: item.name,
            coverUrl: item.coverUrl,
          ),
        );
        return;
      default:
        showAppSnackBar(context, content: Text('${item.type}: ${item.name}'));
        return;
    }
  }

  /// [position] and [onSaveCover] come from a right click on a computer.
  void _showTrackBottomSheet(
    ExploreItem item,
    BuildContext itemContext, {
    int? previewCacheWidth,
    Offset? position,
    VoidCallback? onSaveCover,
  }) {
    void openAlbum() =>
        _navigateToTrackAlbum(item, previewCacheWidth: previewCacheWidth);

    if (materialPhoneLayout(context)) {
      final l10n = context.l10n;
      showContextMenu(
        itemContext,
        position: Offset.zero,
        subject: MenuSubject(
          title: item.name,
          subtitle: item.artists,
          art: item.coverUrl,
          explicit: item.explicit == true,
        ),
        groups: [
          [
            ContextMenuAction(
              icon: Icons.download_outlined,
              label: l10n.downloadTitle,
              onSelected: () => _handleExploreTrackPrimaryAction(item),
            ),
          ],
          [
            ContextMenuAction(
              icon: Icons.album_outlined,
              label: l10n.homeGoToAlbum,
              kind: MenuKind.album,
              short: item.albumName?.trim().isNotEmpty == true
                  ? item.albumName
                  : null,
              value: item.albumName?.trim().isNotEmpty == true
                  ? l10n.trackAlbum
                  : null,
              art: item.coverUrl,
              onSelected: openAlbum,
            ),
            if (item.artists.trim().isNotEmpty)
              ContextMenuAction(
                icon: Icons.person_outline_rounded,
                label: l10n.mornyeGoToArtist,
                kind: MenuKind.artist,
                short: item.artists,
                value: l10n.trackArtist,
                onSelected: () => navigateToArtistCredits(
                  context,
                  artistNames: item.artists,
                  extensionId: item.providerId,
                ),
              ),
          ],
          if (item.coverUrl?.isNotEmpty == true)
            [
              ContextMenuAction(
                icon: Icons.image_outlined,
                label: l10n.trackSaveCoverArt,
                onSelected: () => saveCoverArt(
                  context,
                  ref,
                  coverUrl: item.coverUrl,
                  baseName: '${item.artists} - ${item.name}',
                ),
              ),
            ],
        ],
      );
      return;
    }

    if (isDesktopPlatform) {
      final origin =
          position ??
          contextMenuPositionBelow(itemContext) ??
          contextMenuOriginOf(itemContext) ??
          MediaQuery.sizeOf(context).center(Offset.zero);
      showContextMenu(
        itemContext,
        position: origin,
        groups: [
          [
            ContextMenuAction(
              icon: Icons.download,
              label: context.l10n.downloadTitle,
              kind: MenuKind.download,
              onSelected: () => _handleExploreTrackPrimaryAction(item),
            ),
            ContextMenuAction(
              icon: Icons.album,
              label: context.l10n.homeGoToAlbum,
              kind: MenuKind.album,
              onSelected: openAlbum,
            ),
          ],
          if (onSaveCover != null)
            [
              ContextMenuAction(
                icon: Icons.image_outlined,
                label: context.l10n.trackSaveCoverArt,
                onSelected: onSaveCover,
              ),
            ],
        ],
      );
      return;
    }
    if (context.isMornye) {
      final box = itemContext.findRenderObject();
      final anchor = box is RenderBox && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null;
      showMornyeContextMenu<void>(
        context: itemContext,
        // Featured cards can exceed the menu helper's page-size heuristic.
        anchor: anchor,
        builder: (menuContext) => MornyeContextMenu(
          groups: [
            [
              MornyeMenuAction(
                icon: mornyeIconFor(Icons.download),
                label: menuContext.l10n.downloadTitle,
                onPressed: () {
                  Navigator.pop(menuContext);
                  _handleExploreTrackPrimaryAction(item);
                },
              ),
              MornyeMenuAction(
                icon: mornyeIconFor(Icons.album),
                label: menuContext.l10n.homeGoToAlbum,
                onPressed: () {
                  Navigator.pop(menuContext);
                  openAlbum();
                },
              ),
            ],
          ],
        ),
      );
      return;
    }

    final colorScheme = Theme.of(context).colorScheme;

    if (materialRefreshedLayout(context)) {
      // The song menu's frame: the song, then its two actions as rows.
      showAppModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        builder: (context) => SongActionSheet(
          header: SongSheetHeader(
            title: item.name,
            explicit: item.explicit == true,
            coverUrl: item.coverUrl,
            wrapCover: (cover) => DownloadableCover(
              coverUrl: item.coverUrl,
              baseName: '${item.artists} - ${item.name}',
              child: cover,
            ),
            artist: ClickableArtistName(
              artistName: item.artists,
              coverUrl: item.coverUrl,
              extensionId: item.providerId,
            ),
          ),
          groups: [
            [
              SettingsItem(
                icon: Icons.download_outlined,
                title: context.l10n.downloadTitle,
                showChevron: false,
                onTap: () {
                  Navigator.pop(context);
                  _handleExploreTrackPrimaryAction(item);
                },
              ),
              SettingsItem(
                icon: Icons.album_outlined,
                title: context.l10n.homeGoToAlbum,
                showChevron: false,
                onTap: () {
                  Navigator.pop(context);
                  openAlbum();
                },
              ),
            ],
          ],
        ),
      );
      return;
    }

    showAppModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppSheetHandle(),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  DownloadableCover(
                    coverUrl: item.coverUrl,
                    baseName: '${item.artists} - ${item.name}',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LocalOrNetworkCoverImage(
                        url: item.coverUrl ?? '',
                        width: 64,
                        height: 64,
                        placeholder: (_) => Container(
                          width: 64,
                          height: 64,
                          color: colorScheme.surfaceContainerHighest,
                          child: Icon(
                            Icons.music_note,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExplicitTrackTitle(
                          title: item.name,
                          explicit: item.explicit == true,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        ClickableArtistName(
                          artistName: item.artists,
                          coverUrl: item.coverUrl,
                          extensionId: item.providerId,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Material sheets separate the header by space alone.
            if (context.isMornye) const Divider(height: 1),
            AppSheetOptions(
              children: [
                ListTile(
                  leading: Icon(Icons.download, color: colorScheme.primary),
                  title: Text(context.l10n.downloadTitle),
                  onTap: () {
                    Navigator.pop(context);
                    _handleExploreTrackPrimaryAction(item);
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.album,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  title: Text(context.l10n.homeGoToAlbum),
                  onTap: () {
                    Navigator.pop(context);
                    openAlbum();
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _handleExploreTrackPrimaryAction(ExploreItem item) async {
    final settings = ref.read(settingsProvider);

    final track = Track(
      id: item.id,
      name: item.name,
      artistName: item.artists,
      albumName: item.albumName ?? '',
      albumId: item.albumId,
      duration: item.durationMs ~/ 1000,
      trackNumber: null,
      discNumber: null,
      totalDiscs: null,
      isrc: null,
      releaseDate: item.releaseDate,
      coverUrl: item.coverUrl,
      source: _providerIdForExploreItem(item),
      explicit: item.explicit,
    );

    if (settings.askQualityBeforeDownload || settings.allowQualityVariants) {
      DownloadServicePicker.show(
        context,
        trackName: track.name,
        artistName: track.artistName,
        coverUrl: track.coverUrl,
        onSelect: (quality, service) {
          ref
              .read(downloadQueueProvider.notifier)
              .addToQueue(track, service, qualityOverride: quality);
          showAddedToQueueSnackBar(context, track.name);
        },
      );
    } else {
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
      ref.read(downloadQueueProvider.notifier).addToQueue(track, service);
      showAddedToQueueSnackBar(context, track.name);
    }
  }

  /// Each home-feed section becomes a browse tile without requiring the
  /// provider to expose a separate genre catalog.
  Widget _buildBrowseSliver() {
    return Consumer(
      builder: (context, ref, _) {
        final sections = ref
            .watch(exploreProvider.select((s) => s.sections))
            .where((section) => section.items.isNotEmpty)
            .toList();
        final inset = 16 + homeContentInset(context);
        if (sections.isEmpty) {
          // A failed feed says so where its tiles would be; desktop has no
          // pull to refresh.
          final failed =
              ref.watch(homeFeedExtensionProvider) != null &&
              ref.watch(
                exploreProvider.select((s) => s.error != null && !s.isLoading),
              );
          if (!failed) {
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          }
          if (searchMornyeDesktop(context)) {
            return SliverPadding(
              padding: const EdgeInsets.only(top: 48, bottom: 12),
              sliver: SliverToBoxAdapter(
                child: Center(
                  child: _SearchDesktopNotice(
                    title: context.l10n.searchFeedLoadFailed,
                    actionLabel: context.l10n.dialogRetry,
                    onAction: () =>
                        ref.read(exploreProvider.notifier).refresh(),
                  ),
                ),
              ),
            );
          }
          return SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 16, inset, 12),
            sliver: SliverToBoxAdapter(
              child: ErrorCard(
                error: context.l10n.searchFeedLoadFailed,
                colorScheme: Theme.of(context).colorScheme,
                onRetry: () => ref.read(exploreProvider.notifier).refresh(),
              ),
            ),
          );
        }
        // Sections often lead with the same playlist; each tile shows a cover
        // no earlier tile used. Square covers come first, since the tile
        // shows its artwork uncropped. Feeds send empty strings for missing
        // covers.
        final used = <String>{};
        final covers = [
          for (final section in sections)
            section.items
                .expand((item) => [item.coverUrl, item.featuredCoverUrl])
                .whereType<String>()
                .where((url) => url.isNotEmpty)
                .firstWhere(used.add, orElse: () => ''),
        ];
        // Home's heading, edge and shelf gap.
        final edge = searchCoverEdge(context);
        final gap = searchShelfGap(context);
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: _SearchDesktopHeading(title: context.l10n.searchBrowse),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(edge, 0, edge, 24),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 260,
                  childAspectRatio: 16 / 10,
                  mainAxisSpacing: gap,
                  crossAxisSpacing: gap,
                ),
                itemCount: sections.length,
                itemBuilder: (context, index) => KeyedSubtree(
                  key: ValueKey('browse-${sections[index].uri}'),
                  child: _buildBrowseTile(
                    sections[index],
                    covers[index].isEmpty ? null : covers[index],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// A tile made of its cover: the square cover whole at the end, edge to
  /// edge, eases into a blur of itself that fills the tile, tinted in the
  /// cover's own color under the title.
  Widget _buildBrowseTile(ExploreSection section, String? cover) {
    final appScheme = Theme.of(context).colorScheme;
    return CoverPaletteBuilder(
      imageSource: cover,
      builder: (context, scheme) {
        // Until the palette arrives the builder hands back the app scheme;
        // a neutral fill avoids flashing the accent color first.
        final resolved = !identical(scheme, appScheme);
        final fill = resolved
            ? scheme.primaryContainer
            : appScheme.surfaceContainerHighest;
        final onFill = resolved
            ? scheme.onPrimaryContainer
            : appScheme.onSurface;
        return Semantics(
          button: true,
          label: section.title,
          excludeSemantics: true,
          child: PhonePressable(
            builder: (_, pressed) => Material(
              color: fill,
              // Home's cover corners; no ink, as shelf tiles on a computer.
              borderRadius: BorderRadius.circular(_homeShelfRadiusOf(context)),
              clipBehavior: Clip.antiAlias,
              child: ShelfTileInk(
                onHighlightChanged: pressed,
                onTap: () => _openExploreSection(section),
                borderRadius: BorderRadius.circular(
                  _homeShelfRadiusOf(context),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final height = constraints.maxHeight;
                    final width = constraints.maxWidth;
                    final direction = Directionality.of(context);
                    final coverStart = math.max(0.0, 1 - height / width);
                    // Both layers share the square foreground's image-cache key.
                    // Positioned.fill still stretches the blur across the tile.
                    final artwork = cover == null
                        ? null
                        : CachedCoverImage(
                            imageUrl: cover,
                            width: height,
                            errorWidget: (context, url, error) =>
                                const SizedBox.shrink(),
                          );
                    return Stack(
                      children: [
                        if (artwork != null) ...[
                          // The whole tile is the cover's blur, so the sharp
                          // cover dissolves into itself.
                          Positioned.fill(
                            child: ImageFiltered(
                              imageFilter: ui.ImageFilter.blur(
                                sigmaX: 28,
                                sigmaY: 28,
                                tileMode: TileMode.clamp,
                              ),
                              child: artwork,
                            ),
                          ),
                          // The tile's color over the blur, under the title.
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: AlignmentDirectional.centerStart,
                                  end: AlignmentDirectional.centerEnd,
                                  colors: [
                                    for (final alpha in const [
                                      0.88,
                                      0.8,
                                      0.5,
                                      0.15,
                                      0.0,
                                    ])
                                      fill.withValues(alpha: alpha),
                                  ],
                                  stops: [
                                    for (final at in [
                                      0.0,
                                      coverStart - 0.06,
                                      coverStart + 0.1,
                                      coverStart + 0.26,
                                      coverStart + 0.4,
                                    ])
                                      at.clamp(0.0, 1.0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // The sharp cover, eased in from its blur.
                          PositionedDirectional(
                            top: 0,
                            bottom: 0,
                            end: 0,
                            width: height,
                            child: ShaderMask(
                              blendMode: BlendMode.dstIn,
                              shaderCallback: (rect) => LinearGradient(
                                begin: AlignmentDirectional.centerStart,
                                end: AlignmentDirectional.centerEnd,
                                colors: const [
                                  Color(0x00000000),
                                  Color(0x00000000),
                                  Color(0x59000000),
                                  Color(0xcc000000),
                                  Color(0xff000000),
                                ],
                                stops: const [0, 0.14, 0.32, 0.5, 0.68],
                              ).createShader(rect, textDirection: direction),
                              child: artwork,
                            ),
                          ),
                        ],
                        Padding(
                          // The title keeps to the fill, off the sharp cover.
                          padding: EdgeInsetsDirectional.fromSTEB(
                            14,
                            12,
                            cover == null ? 14 : math.max(14.0, width * 0.42),
                            0,
                          ),
                          child: Text(
                            section.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  color: onFill,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _openExploreSection(ExploreSection section) {
    final colorScheme = Theme.of(context).colorScheme;
    pushPage<void>(
      context,
      (_) => _ExploreSectionPage(
        section: section,
        itemExtent: _exploreCardSize(context),
        itemHeight: _exploreSectionHeight(context),
        itemBuilder: (itemContext, item) =>
            _buildExploreItem(itemContext, item, colorScheme),
        onOpen: _navigateToExploreItem,
      ),
    );
  }

  void _navigateToTrackAlbum(ExploreItem item, {int? previewCacheWidth}) {
    if (item.albumId != null && item.albumId!.isNotEmpty) {
      final extensionId = _providerIdForExploreItem(item);
      if (extensionId == null) {
        _showMissingExploreProviderMessage();
        return;
      }

      pushPage<void>(
        context,
        (context) => ExtensionAlbumScreen(
          extensionId: extensionId,
          albumId: item.albumId!,
          albumName: item.albumName ?? '',
          coverUrl: item.coverUrl,
          previewCacheWidth: previewCacheWidth,
        ),
      );
    } else {
      showAppSnackBar(
        context,
        content: Text(context.l10n.homeAlbumInfoUnavailable),
      );
    }
  }
}

/// Every item of one home feed section, opened from a Browse tile. Laid out
/// like a Music category page: featured items as wide editorial cards, songs
/// as rows in columns, and the rest as square artwork.
class _ExploreSectionPage extends StatelessWidget {
  const _ExploreSectionPage({
    required this.section,
    required this.itemExtent,
    required this.itemHeight,
    required this.itemBuilder,
    required this.onOpen,
  });

  final ExploreSection section;
  final double itemExtent;
  final double itemHeight;
  final Widget Function(BuildContext context, ExploreItem item) itemBuilder;
  final ExploreItemTap onOpen;

  static const double _gap = 24;

  static bool _isFeatured(ExploreItem item) =>
      item.featuredCoverUrl?.isNotEmpty == true;

  static int _columns(double width, double minWidth, int maxCount) =>
      ((width + _gap) / (minWidth + _gap)).floor().clamp(1, maxCount);

  String _typeLabel(BuildContext context, String type) => switch (type) {
    'album' => context.l10n.recentTypeAlbum,
    'playlist' => context.l10n.recentTypePlaylist,
    'artist' => context.l10n.recentTypeArtist,
    'track' => context.l10n.recentTypeSong,
    _ => '',
  };

  Widget _featuredCard(BuildContext context, ExploreItem item, double width) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final radius = BorderRadius.circular(context.tokens.radiusThumb);
    final cover = item.coverUrl;
    final thumbSize = width * 0.16;
    final description = item.description?.trim() ?? '';
    return Builder(
      builder: (itemContext) => InkWell(
        borderRadius: radius,
        onTap: () => onOpen(
          item,
          itemContext,
          previewCacheWidth: CachedCoverImage.cacheExtentForLogicalSize(
            itemContext,
            cover == item.featuredCoverUrl ? width : thumbSize,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _typeLabel(context, item.type).toUpperCase(),
              maxLines: 1,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge,
            ),
            Text(
              item.artists,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: radius,
              child: SizedBox(
                width: width,
                height: width * 2 / 3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CachedCoverImage(
                      imageUrl: item.featuredCoverUrl!,
                      errorWidget: (context, url, error) => ColoredBox(
                        color: colorScheme.surfaceContainerHighest,
                      ),
                    ),
                    if (description.isNotEmpty)
                      // The caption sits on artwork; dim its lower edge.
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00000000), Color(0x99000000)],
                            stops: [0.55, 1],
                          ),
                        ),
                      ),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 14,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(
                              description,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (item.type == 'album' &&
                              cover != null &&
                              cover.isNotEmpty &&
                              cover != item.featuredCoverUrl) ...[
                            const SizedBox(width: 12),
                            CachedCoverImage(
                              imageUrl: cover,
                              width: thumbSize,
                              height: thumbSize,
                              borderRadius: radius,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Room for the cover, or for both lines once the text is larger.
  double _songRowHeight(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return math.max(
      context.tokens.coverList + 12,
      textLineHeight(context, textTheme.bodyLarge, 16) +
          textLineHeight(context, textTheme.bodyMedium, 14) +
          4,
    );
  }

  Widget _songRow(BuildContext context, ExploreItem item) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final coverSize = context.tokens.coverList;
    final cover = item.coverUrl;
    Widget fallback() => ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Icon(Icons.music_note, color: colorScheme.onSurfaceVariant),
    );
    return Builder(
      builder: (itemContext) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onOpen(item, itemContext),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(context.tokens.radiusThumb),
              child: SizedBox.square(
                dimension: coverSize,
                child: LocalOrNetworkCoverImage(
                  url: cover ?? '',
                  width: coverSize,
                  height: coverSize,
                  placeholder: (_) => fallback(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                      width: 0.5,
                    ),
                  ),
                ),
                child: SizedBox(
                  height: _songRowHeight(context),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ExplicitTrackTitle(
                              title: item.name,
                              explicit: item.explicit == true,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge,
                            ),
                            Text(
                              item.artists,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Builder(
                        builder: (buttonContext) => AppIconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).moreButtonTooltip,
                          icon: Icon(
                            Icons.more_horiz,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          onPressed: () => onOpen(item, buttonContext),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inset = 18 + wideListInset(context);
    final featured = section.items.where(_isFeatured).toList();
    final songs = section.items
        .where((item) => !_isFeatured(item) && item.type == 'track')
        .toList();
    final artwork = section.items
        .where((item) => !_isFeatured(item) && item.type != 'track')
        .toList();
    final scaler = MediaQuery.textScalerOf(context);
    final textTheme = Theme.of(context).textTheme;
    // Label, title and subtitle above each featured image.
    final featuredText =
        scaler.scale(textTheme.labelSmall?.fontSize ?? 11) * 1.4 +
        2 * scaler.scale(textTheme.bodyLarge?.fontSize ?? 17) * 1.3 +
        8;
    final songRowHeight = _songRowHeight(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: section.title),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 8, inset, 24),
            sliver: SliverLayoutInfoBuilder(
              select: (constraints) => constraints.crossAxisExtent,
              builder: (context, width) {
                final featuredColumns = _columns(width, 360, 3);
                final featuredWidth =
                    (width - _gap * (featuredColumns - 1)) / featuredColumns;
                return SliverMainAxisGroup(
                  slivers: [
                    if (featured.isNotEmpty)
                      SliverPadding(
                        padding: const EdgeInsets.only(bottom: _gap),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: featuredColumns,
                                crossAxisSpacing: _gap,
                                mainAxisSpacing: _gap,
                                mainAxisExtent:
                                    featuredText + featuredWidth * 2 / 3,
                              ),
                          itemCount: featured.length,
                          itemBuilder: (context, index) => KeyedSubtree(
                            key: ValueKey(
                              'section-featured-${featured[index].uri}',
                            ),
                            child: _featuredCard(
                              context,
                              featured[index],
                              featuredWidth,
                            ),
                          ),
                        ),
                      ),
                    if (songs.isNotEmpty)
                      SliverPadding(
                        padding: const EdgeInsets.only(bottom: _gap),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: _columns(width, 320, 3),
                                crossAxisSpacing: _gap,
                                mainAxisExtent: songRowHeight,
                              ),
                          itemCount: songs.length,
                          itemBuilder: (context, index) => KeyedSubtree(
                            key: ValueKey('section-song-${songs[index].uri}'),
                            child: _songRow(context, songs[index]),
                          ),
                        ),
                      ),
                    if (artwork.isNotEmpty)
                      // Cards keep their fixed width, so a cell narrower than
                      // a card would crop its cover. Fit whole cards per row
                      // and center each one in its cell instead.
                      SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: math.max(
                            1,
                            (width / itemExtent).floor(),
                          ),
                          mainAxisExtent: itemHeight,
                          mainAxisSpacing: 12,
                        ),
                        itemCount: artwork.length,
                        itemBuilder: (context, index) => Align(
                          key: ValueKey('section-item-${artwork[index].uri}'),
                          alignment: Alignment.topCenter,
                          child: Builder(
                            builder: (itemContext) =>
                                itemBuilder(itemContext, artwork[index]),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}
