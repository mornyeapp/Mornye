// ignore_for_file: invalid_use_of_protected_member
part of 'home_tab.dart';

/// Search results once the content is [searchCoverLayoutMinWidth] wide, on
/// tablets and desktop windows: every filter, Songs included, shows a grid
/// of covers, and the All view shows one shelf of covers per kind.
extension _HomeTabSearchWideUI on _HomeTabState {
  List<Widget> _buildWideSearchResults({
    required WidgetRef resultsRef,
    required List<Track> tracks,
    required bool isLoading,
    required String? error,
    required ColorScheme colorScheme,
    required bool hasResults,
    required bool showEmptySearchResult,
    required bool showLocalLibraryIndicator,
    required List<Extension> extensions,
  }) {
    final currentSearchProvider = resultsRef.watch(
      settingsProvider.select((s) => s.searchProvider),
    );
    final defaultSearchTab = resultsRef.watch(
      settingsProvider.select((s) => s.defaultSearchTab),
    );
    final selectedSearchFilter = resultsRef.watch(
      trackProvider.select((s) => s.selectedSearchFilter),
    );
    final displayFilter = HomeSearchProviderPolicy.displayFilterSelection(
      selectedSearchFilter,
      defaultSearchTab,
      currentSearchProvider,
      extensions,
    );
    final overview = displayFilter == 'all';
    final filters = _resolveSearchFilters(
      context,
      currentSearchProvider,
      extensions,
    );
    String? filterFor(String kind) => filters
        .where((filter) => canonicalExtensionSearchFilterId(filter.id) == kind)
        .firstOrNull
        ?.id;

    final hasActualData = tracks.isNotEmpty;
    // The results fade in once over the skeleton's place; a new search
    // shows the skeleton again, while results that refine keep the stage.
    Widget reveal({required bool loading, required Widget sliver}) =>
        LoadedSliverFadeIn(
          key: const ValueKey('wide-search-results'),
          loading: loading,
          sliver: sliver,
        );
    if (!hasActualData && isLoading) {
      return [
        reveal(
          loading: true,
          sliver: SliverToBoxAdapter(
            child: HomeSearchSkeleton(
              layout: switch (overview
                  ? 'all'
                  : canonicalExtensionSearchFilterId(displayFilter)) {
                'all' => HomeSearchSkeletonLayout.overview,
                'artist' => HomeSearchSkeletonLayout.artistGrid,
                'track' ||
                'album' ||
                'playlist' => HomeSearchSkeletonLayout.coverGrid,
                _ => HomeSearchSkeletonLayout.rows,
              },
            ),
          ),
        ),
      ];
    }
    if (!hasResults) {
      return [const SliverToBoxAdapter(child: SizedBox.shrink())];
    }

    final buckets = _getSearchResultBuckets(tracks);
    final sortedTrackResults = _sortTrackResults(
      buckets.realTracks,
      buckets.realTrackIndexes,
    );
    final songs = sortedTrackResults.tracks;
    final songIndexes = sortedTrackResults.indexes;

    final slivers = _searchStatusSlivers(
      error: error,
      isLoading: isLoading,
      showEmptyResult: showEmptySearchResult && !hasActualData,
      colorScheme: colorScheme,
    );
    // A compact preview of result types precedes the full shelves. The
    // provider does not supply a relevance ranking across different types.
    final topResults = overview && context.isMornye;
    final history = _historySnapshot.pagedHistoryFor(songs);
    // A Material first heading sits close under the filters.
    var firstHeading = true;

    Widget song(int index, {double? extent}) => _SearchSongResult(
      // Result ids can repeat; the result index keeps each unique.
      key: ValueKey(
        extent == null
            ? 'top-track-${songs[index].id}'
            : 'track-${songs[index].id}#${songIndexes[index]}',
      ),
      track: songs[index],
      extent: extent,
      history: history(index),
      showLocalLibraryIndicator: showLocalLibraryIndicator,
      onDownload: ({bool forceQualityPicker = false}) => _downloadTrack(
        songIndexes[index],
        forceQualityPicker: forceQualityPicker,
      ),
      onSaveCover: () => _saveSearchResultCover(songs[index]),
    );
    void addSongs() {
      final songFilter = overview ? filterFor('track') : null;
      Widget cell(BuildContext context, int index, double extent) =>
          song(index, extent: extent);
      slivers
        ..add(
          _buildResultSectionHeader(
            title: context.l10n.searchSongs,
            colorScheme: colorScheme,
            // Sort and the view button sit beside the filters.
            showSortButton: false,
            first: firstHeading,
            onShowAll: songFilter == null
                ? null
                : () => _selectSearchFilter(songFilter),
          ),
        )
        ..add(
          overview
              ? _buildSearchCoverShelf(songs.length, 'track', cell)
              : _buildSearchCoverGrid(songs.length, cell),
        );
      firstHeading = false;
    }

    if (topResults) {
      final albums = _sortCollectionResults(buckets.albumItems);
      final playlists = _sortCollectionResults(buckets.playlistItems);
      final picks = [
        for (final (kind, index) in _topResultPicks(
          songs: songs.length,
          albums: albums.length,
          playlists: playlists.length,
        ))
          switch (kind) {
            'track' => song(index),
            'album' => _SearchCollectionResult(
              key: ValueKey('top-album-${albums[index].id}'),
              item: albums[index],
              onTap: () => _navigateToExtensionAlbum(albums[index]),
              onSaveCover: () => _saveSearchResultCover(albums[index]),
            ),
            _ => _SearchCollectionResult(
              key: ValueKey('top-playlist-${playlists[index].id}'),
              item: playlists[index],
              onTap: () => _navigateToExtensionPlaylist(playlists[index]),
              onSaveCover: () => _saveSearchResultCover(playlists[index]),
            ),
          },
      ];
      if (picks.isNotEmpty) {
        slivers
          ..add(
            _buildResultSectionHeader(
              title: context.l10n.searchResults,
              colorScheme: colorScheme,
              showSortButton: false,
            ),
          )
          ..add(_buildSearchTopResults(picks));
      }
    }

    var songsAdded = false;
    if (overview && !topResults && songs.isNotEmpty) {
      addSongs();
      songsAdded = true;
    }

    for (final (sorted, kind, title, open) in _searchCollections(buckets)) {
      // Songs follow the albums under the mixed preview.
      if (topResults && kind == 'playlist' && songs.isNotEmpty) {
        addSongs();
        songsAdded = true;
      }
      if (sorted.isEmpty) continue;
      final filter = overview ? filterFor(kind) : null;
      Widget cell(BuildContext context, int index, double extent) =>
          _SearchCollectionResult(
            key: ValueKey('$kind-${sorted[index].id}'),
            item: sorted[index],
            extent: extent,
            onTap: () => open(sorted[index]),
            onSaveCover: () => _saveSearchResultCover(sorted[index]),
          );
      slivers
        ..add(
          _buildResultSectionHeader(
            title: title,
            colorScheme: colorScheme,
            showSortButton: false,
            first: firstHeading,
            onShowAll: filter == null
                ? null
                : () => _selectSearchFilter(filter),
          ),
        )
        ..add(
          overview
              ? _buildSearchCoverShelf(sorted.length, kind, cell)
              : _buildSearchCoverGrid(sorted.length, cell),
        );
      firstHeading = false;
    }

    if (!songsAdded && songs.isNotEmpty) addSongs();

    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 16)));
    return [
      reveal(loading: false, sliver: SliverMainAxisGroup(slivers: slivers)),
    ];
  }

  /// Which results fill the preview cards: a song first, then the first
  /// album, more songs and the first playlist. A kind that runs out gives its
  /// place to the next one that has results left.
  List<(String, int)> _topResultPicks({
    required int songs,
    required int albums,
    required int playlists,
  }) {
    final counts = {'track': songs, 'album': albums, 'playlist': playlists};
    final used = {'track': 0, 'album': 0, 'playlist': 0};
    bool left(String kind) => used[kind]! < counts[kind]!;
    final picks = <(String, int)>[];
    for (final slot in const [
      'track',
      'album',
      'track',
      'track',
      'track',
      'playlist',
    ]) {
      final kind = left(slot) ? slot : counts.keys.where(left).firstOrNull;
      if (kind == null) break;
      picks.add((kind, used[kind]!));
      used[kind] = used[kind]! + 1;
    }
    return picks;
  }

  Widget _buildSearchTopResults(List<Widget> cards) {
    final edge = searchCoverEdge(context);
    final height = MediaQuery.textScalerOf(
      context,
    ).scale(searchTopResultHeight);
    return SliverPadding(
      padding: EdgeInsetsDirectional.fromSTEB(edge, 0, edge, 8),
      sliver: SliverLayoutInfoBuilder<double>(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, width) => SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: searchTopResultColumns(width),
            mainAxisSpacing: searchCoverGap,
            crossAxisSpacing: searchCoverGap,
            mainAxisExtent: height,
          ),
          itemCount: cards.length,
          itemBuilder: (context, index) => cards[index],
        ),
      ),
    );
  }

  /// [items] in the chosen sort. Collections have no duration, so the
  /// duration sorts keep the provider's order.
  List<Track> _sortCollectionResults(List<Track> items) {
    final option = _searchSortOption;
    if (items.length < 2 ||
        option == HomeSearchSortOption.defaultOrder ||
        option == HomeSearchSortOption.durationAsc ||
        option == HomeSearchSortOption.durationDesc) {
      return items;
    }
    if (_sortedCollectionsMode != option) {
      _sortedCollectionsMode = option;
      _sortedCollectionsCache.clear();
    }
    final cached = _sortedCollectionsCache[items];
    if (cached != null) return cached;
    final sorted = sortHomeSearchItems<Track>(
      items: items,
      option: option,
      nameOf: (item) => item.name,
      artistOf: (item) => item.artistName,
      durationOf: (item) => item.duration,
      dateOf: (item) => item.releaseDate,
      albumOf: (item) => item.albumName,
      discOf: (item) => item.discNumber,
      trackOf: (item) => item.trackNumber,
    );
    _sortedCollectionsCache[items] = sorted;
    return sorted;
  }

  /// A filtered kind: [count] covers from [cell] in as many columns as the
  /// pane fits.
  Widget _buildSearchCoverGrid(
    int count,
    Widget Function(BuildContext context, int index, double extent) cell,
  ) {
    final edge = searchCoverEdge(context);
    return SliverPadding(
      padding: EdgeInsetsDirectional.fromSTEB(edge, 0, edge, 8),
      // Rebuilds when the pane is resized, not while it scrolls.
      sliver: SliverLayoutInfoBuilder<double>(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, width) {
          final extent = searchCoverGridExtent(width);
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: searchCoverGridColumns(width),
              mainAxisSpacing: searchCoverGap,
              crossAxisSpacing: searchCoverGap,
              mainAxisExtent: extent + searchCoverTextHeight(context),
            ),
            itemCount: count,
            itemBuilder: (context, index) => cell(context, index, extent),
          );
        },
      ),
    );
  }

  /// One [kind] in the All view: [count] covers from [cell] in a row that
  /// scrolls sideways, with arrows for a mouse on desktop.
  Widget _buildSearchCoverShelf(
    int count,
    String kind,
    Widget Function(BuildContext context, int index, double extent) cell,
  ) {
    final edge = searchCoverEdge(context);
    return SliverToBoxAdapter(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final extent = searchShelfExtentFor(
            context,
            constraints.maxWidth,
            round: kind == 'artist',
          );
          return SizedBox(
            height: extent + searchCoverTextHeight(context) + 8,
            child: DesktopScrollArrows(
              key: ValueKey('search-shelf-$kind'),
              builder: (context, controller) => ListView.separated(
                controller: controller,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: edge),
                itemCount: count,
                separatorBuilder: (_, _) =>
                    SizedBox(width: searchShelfGap(context)),
                itemBuilder: (context, index) => SizedBox(
                  width: extent,
                  child: cell(context, index, extent),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One result preview card: small artwork, title and "Kind · name", with
/// [trailing] at the end, on a tonal rounded rectangle.
class _SearchTopResultCard extends StatelessWidget {
  const _SearchTopResultCard({
    required this.coverUrl,
    required this.placeholderIcon,
    required this.title,
    required this.kindLabel,
    required this.artistName,
    required this.explicit,
    required this.trailing,
    required this.onTap,
    this.onLongPress,
    required this.onContextMenu,
    this.opensPage = false,
  });

  static const _artwork = 42.0;

  final String? coverUrl;
  final IconData placeholderIcon;
  final String title;
  final String kindLabel;
  final String artistName;
  final bool explicit;
  final Widget trailing;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<Offset> onContextMenu;

  /// An album or playlist, which a computer ends in a chevron.
  final bool opensPage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final radius = BorderRadius.circular(10);
    final placeholder = Container(
      width: _artwork,
      height: _artwork,
      color: colorScheme.surfaceContainerHighest,
      child: Icon(
        placeholderIcon,
        size: 20,
        color: colorScheme.onSurfaceVariant,
      ),
    );
    final subtitle = artistName.isEmpty
        ? kindLabel
        : '$kindLabel · $artistName';
    // A computer sets the reference app's filled tile.
    if (searchMornyeDesktop(context)) {
      return _SearchDesktopTile(
        artwork: _SearchDesktopArtwork(
          url: coverUrl,
          icon: placeholderIcon,
          size: _SearchDesktopTile.artworkSize,
        ),
        title: title,
        subtitle: subtitle,
        explicit: explicit,
        chevron: opensPage,
        onTap: onTap,
        onMenu: (anchor) => onContextMenu(anchor.bottomLeft),
      );
    }
    return DesktopContextMenuRegion(
      onContextMenu: onContextMenu,
      child: Material(
        color: colorScheme.onSurface.withValues(alpha: 0.08),
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          hoverColor: colorScheme.onSurface.withValues(alpha: 0.05),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: coverUrl?.isNotEmpty == true
                      ? CachedCoverImage(
                          imageUrl: coverUrl!,
                          width: _artwork,
                          height: _artwork,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) => placeholder,
                        )
                      : placeholder,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExplicitTrackTitle(
                        title: title,
                        explicit: explicit,
                        maxLines: 1,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 13,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Top results and cover shelves share song activation and local status.
class _SearchSongResult extends ConsumerWidget {
  const _SearchSongResult({
    super.key,
    required this.track,
    required this.history,
    required this.showLocalLibraryIndicator,
    required this.onDownload,
    required this.onSaveCover,
    required this.extent,
  });

  final Track track;
  final ProviderListenable<bool> history;
  final bool showLocalLibraryIndicator;
  final void Function({bool forceQualityPicker}) onDownload;
  final VoidCallback onSaveCover;
  final double? extent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:isInHistory, :isQueued, :isInLocalLibrary) = _watchSearchSong(
      ref,
      track,
      history,
      showLocalLibraryIndicator,
    );
    void activate() => _TrackItemWithStatus.activate(
      context,
      ref,
      track,
      isQueued: isQueued,
      isInHistory: isInHistory,
      isInLocalLibrary: isInLocalLibrary,
      onDownload: onDownload,
    );
    void showOptions({Offset? position, bool held = false}) =>
        TrackCollectionQuickActions.showTrackOptionsSheet(
          context,
          ref,
          track,
          position: position,
          held: held,
          hasLocalPlaybackCandidate: isInHistory || isInLocalLibrary,
          onSaveCover: !context.isMornye && track.coverUrl?.isNotEmpty == true
              ? onSaveCover
              : null,
        );
    if (extent case final size?) {
      return _searchCoverCell(
        context,
        item: track,
        extent: size,
        onTap: activate,
        onSaveCover: onSaveCover,
        onContextMenu: (position) => showOptions(position: position),
        onLongPress: () => showOptions(held: true),
        isInLocalLibrary: isInLocalLibrary,
      );
    }
    return _SearchTopResultCard(
      coverUrl: track.coverUrl,
      placeholderIcon: Icons.music_note,
      title: track.name,
      kindLabel: context.l10n.recentTypeSong,
      artistName: track.artistName,
      explicit: track.explicit == true,
      onTap: activate,
      onLongPress: () => showOptions(held: true),
      onContextMenu: (position) => showOptions(position: position),
      trailing: IconButton(
        tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
        iconSize: 18,
        icon: const Icon(CupertinoIcons.ellipsis),
        onPressed: showOptions,
      ),
    );
  }
}

/// A collection opens on click and offers its cover on right click.
class _SearchCollectionResult extends StatelessWidget {
  const _SearchCollectionResult({
    super.key,
    required this.item,
    this.extent,
    required this.onTap,
    required this.onSaveCover,
  });

  final Track item;
  final double? extent;
  final VoidCallback onTap;
  final VoidCallback onSaveCover;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hasCover = item.coverUrl?.isNotEmpty == true;
    void showOptions(Offset position) => showContextMenu(
      context,
      position: position,
      groups: [
        [
          ContextMenuAction(
            icon: Icons.open_in_new,
            label: l10n.desktopMenuOpen,
            onSelected: onTap,
          ),
          if (hasCover)
            ContextMenuAction(
              icon: Icons.image_outlined,
              label: l10n.trackSaveCoverArt,
              onSelected: onSaveCover,
            ),
        ],
      ],
    );
    if (extent case final size?) {
      return _searchCoverCell(
        context,
        item: item,
        extent: size,
        onTap: onTap,
        onSaveCover: onSaveCover,
        onContextMenu: showOptions,
      );
    }
    return _SearchTopResultCard(
      coverUrl: item.coverUrl,
      placeholderIcon: item.isPlaylistItem ? Icons.playlist_play : Icons.album,
      title: item.name,
      kindLabel: item.isPlaylistItem
          ? l10n.recentTypePlaylist
          : l10n.recentTypeAlbum,
      artistName: item.artistName,
      explicit: item.explicit == true,
      opensPage: true,
      onTap: onTap,
      onContextMenu: showOptions,
      trailing: Padding(
        padding: const EdgeInsetsDirectional.only(end: 12),
        child: AppIcon.adaptive(
          Icons.chevron_right,
          size: 14,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Shelves and grids use the same cover, caption and pointer states.
/// Songs add playback controls, collections zoom into the detail page.
Widget _searchCoverCell(
  BuildContext context, {
  required Track item,
  required double extent,
  required VoidCallback onTap,
  required VoidCallback onSaveCover,
  required ValueChanged<Offset> onContextMenu,
  VoidCallback? onLongPress,
  bool isInLocalLibrary = false,
}) {
  final theme = Theme.of(context);
  final colorScheme = theme.colorScheme;
  final l10n = context.l10n;
  final mornye = context.isMornye;
  final isArtist = item.isArtistItem;
  final song = !item.isCollection;
  final hasCover = item.coverUrl?.isNotEmpty == true;
  final desktopMornye = searchMornyeDesktop(context);
  // The Library grids' cover corners; Home's shelf corners on a computer.
  final radius = BorderRadius.circular(
    desktopMornye
        ? _homeShelfRadiusOf(context)
        : mornye
        ? 8
        : 12,
  );

  // A refreshed Material artist without a picture keeps its shape in tone.
  final tonalArtist = isArtist && materialRefreshedLayout(context);
  final placeholder = Container(
    width: extent,
    height: extent,
    color: tonalArtist
        ? colorScheme.secondaryContainer
        : colorScheme.surfaceContainerHighest,
    child: AppIcon(
      song
          ? Icons.music_note
          : isArtist
          ? Icons.person
          : item.isPlaylistItem
          ? Icons.playlist_play
          : Icons.album,
      size: extent * 0.3,
      color: tonalArtist
          ? colorScheme.onSecondaryContainer
          : colorScheme.onSurfaceVariant,
    ),
  );
  // The tight square sizes the image while its desktop decode waits for
  // the resize to settle.
  final image = SizedBox.square(
    dimension: extent,
    child: hasCover
        ? CachedCoverImage(
            imageUrl: item.coverUrl!,
            fit: BoxFit.cover,
            errorWidget: (_, _, _) => placeholder,
          )
        : placeholder,
  );
  final cover = Semantics(
    label:
        '${l10n.dialogDownload} '
        '${l10n.editMetadataFieldCover}: ${item.name}',
    button: hasCover,
    onLongPress: hasCover ? onSaveCover : null,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onLongPress: hasCover ? onSaveCover : null,
      child: isArtist
          ? AppShapeClip(
              kind: AppShapes.artist,
              fallbackRadius: BorderRadius.circular(extent / 2),
              child: image,
            )
          : ClipRRect(borderRadius: radius, child: image),
    ),
  );

  final textAlign = isArtist ? TextAlign.center : TextAlign.start;
  final subtitle = song
      ? item.artistName
      : mornye && isArtist
      ? null
      : _CollectionItemWidget.subtitleOf(context, item);
  final desktopMaterial = isDesktopPlatform && !mornye;
  final cell = DesktopContextMenuRegion(
    onContextMenu: onContextMenu,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        onLongPress: desktopMornye ? null : onLongPress,
        borderRadius: radius,
        // The M3 hover state layer; a pointer press shows as a state
        // layer rather than a ripple. A Mornye computer keeps tiles still.
        hoverColor: desktopMornye
            ? Colors.transparent
            : mornye
            ? null
            : colorScheme.onSurface.withValues(alpha: 0.08),
        highlightColor: desktopMornye
            ? Colors.transparent
            : desktopMaterial
            ? colorScheme.onSurface.withValues(alpha: 0.1)
            : null,
        splashFactory: desktopMaterial || desktopMornye
            ? NoSplash.splashFactory
            : null,
        child: Column(
          crossAxisAlignment: isArtist
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            if (song)
              Stack(
                children: [
                  cover,
                  PositionedDirectional(
                    start: 4,
                    bottom: 4,
                    child: PreviewButton(
                      track: item,
                      size: 28,
                      dense: isDesktopPlatform,
                      overArtwork: true,
                    ),
                  ),
                  if (isInLocalLibrary)
                    const PositionedDirectional(
                      end: 8,
                      top: 8,
                      child: InLibraryBadge(),
                    ),
                ],
              )
            else
              cover,
            if (desktopMornye)
              _SearchCoverCaption(
                title: item.name,
                subtitle: subtitle,
                explicit: item.explicit == true,
                textAlign: textAlign,
              )
            else ...[
              const SizedBox(height: 8),
              Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: textAlign,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: textAlign,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    ),
  );
  return song ? cell : MornyeZoomSource(radius: radius.topLeft.x, child: cell);
}
