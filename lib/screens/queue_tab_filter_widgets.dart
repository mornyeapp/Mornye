part of 'queue_tab.dart';

Future<void> _openFolderSettings(BuildContext context) => openSettingsPart(
  context,
  SettingsPart.folders,
  page: (_) => const LibrarySettingsPage(),
);

/// A touch layout's album cover fades in over its tile once decoded; one
/// already decoded shows at once.
Widget _fadeInTileCover(
  BuildContext context,
  Widget child,
  int? frame,
  bool wasSynchronouslyLoaded,
) => wasSynchronouslyLoaded
    ? child
    : _LocalCoverFade(
        loaded: frame != null,
        backdrop: const SizedBox(),
        child: child,
      );

// The shell changes its bottom padding as the player and navigation bar
// move. Only the thumb and NavBarSliverSpacer need to follow that inset.
Widget _libraryPageScroller({
  required String? Function(double fraction) labelAt,
  required Widget child,
}) {
  final page = LibraryPullRefresh(child: child);
  return Builder(
    builder: (context) {
      final padding = MediaQuery.paddingOf(context);
      return LibraryFastScroller(
        topPadding: padding.top + kToolbarHeight,
        bottomPadding: padding.bottom,
        labelAt: labelAt,
        child: page,
      );
    },
  );
}

extension _QueueTabFilterWidgets on _QueueTabState {
  /// Ctrl or Cmd with the mouse wheel sizes a cover grid on a Material
  /// computer, as a pinch does.
  ValueChanged<double>? _libraryGridWheel(BuildContext context) =>
      isDesktopPlatform && !context.isMornye ? _handleLibraryGridWheel : null;

  /// The count at the start, action buttons at the end, always on one line;
  /// on narrow widths the buttons scale down instead of truncating the count.
  Widget _countHeaderRow(
    BuildContext context,
    String countText,
    List<Widget> actions, {
    bool? toolsShown,
  }) {
    final edge = touchPageMargin(context) + wideListInset(context);
    final tools = Row(mainAxisSize: MainAxisSize.min, children: actions);
    // A phone's tools end on the edge of the boxes under them.
    final phone = materialPhoneLayout(context);
    // The last text button's words end on that edge, not its padding.
    final words = context.isMornye && !isDesktopPlatform ? 12.0 : 0.0;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        edge,
        8,
        edge - words,
        phone ? 4 : 8,
      ),
      child: Row(
        children: [
          // A phone's count rolls its changed digits.
          RollingCountText(
            countText,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              // Tools a mode puts away close their room, not jump; a
              // computer keeps the room, so the rows stay under the pointer.
              child: toolsShown == null
                  ? tools
                  : context.isMornye
                  ? RoomSwitcher(
                      fillsWidth: false,
                      child: toolsShown ? tools : null,
                    )
                  : FoldAway(
                      shown: toolsShown,
                      keepRoom: isDesktopPlatform,
                      child: tools,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// Room under a grid cell's square cover: [gap], a [title] line, a
  /// [subtitle] line and 4dp to spare.
  double _gridCaption(
    BuildContext context,
    double gap,
    TextStyle? title,
    TextStyle? subtitle,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle? style) {
      final size = style?.fontSize ?? 14;
      return scaler.scale(size) * (style?.height ?? 1.4);
    }

    return gap + line(title) + line(subtitle) + 4;
  }

  /// Room under a Material playlist tile's square cover: the 8dp gap, a
  /// `bodyMedium` title, a `bodySmall` line and 4dp to spare. A Mornye tile
  /// is captioned as the Albums page's.
  double? _playlistGridCaption(BuildContext context) {
    if (_mornyeTiles(context)) return mornyeTileCaption(context);
    if (!materialRefreshedLayout(context)) return null;
    final text = Theme.of(context).textTheme;
    return _gridCaption(context, 8, text.bodyMedium, text.bodySmall);
  }

  Widget _buildFilterContent({
    required BuildContext context,
    required WidgetRef pageRef,
    required ColorScheme colorScheme,
    required String filterMode,
    required String historyViewMode,
    required bool hasQueueItems,
    required List<String> notCompletedItemIds,
    required bool listeningStatisticsEnabled,
    required _QueueLibraryPageData page,
    required QueueLibraryCounts counts,
    required bool localLibraryEnabled,
    required LibraryCollectionsState collectionState,
    required bool isPageLoading,
  }) {
    final orderedAlbums = page.orderedAlbums;
    final loaded = _loadedSongs(filterMode, page.items);
    final allFilteredUnifiedItems = page.items;
    final totalTrackCount = switch (filterMode) {
      'singles' => counts.singleTrackCount,
      'albums' || 'playlists' => 0,
      _ => counts.allTrackCount,
    };
    // Controls and grids share the centered column of the track list.
    final edge = touchPageMargin(context) + wideListInset(context);
    // A phone counts the page in the header and keeps its tools there.
    final covers = _coverLibrary(context);

    final showDownloads = hasQueueItems && filterMode != 'albums';
    final activeDownloadIds = showDownloads
        ? notCompletedItemIds
        : const <String>[];
    // The pinned rows lead both the page and swipe navigation. Only rows
    // whose history has arrived have a position in the latter.
    final pinned =
        <
          ({
            DownloadItem item,
            DownloadHistoryItem? history,
            int? navigationIndex,
          })
        >[];
    final bridgeHistoryItems = <DownloadHistoryItem>[];
    if (showDownloads && _completionBridge.isNotEmpty) {
      final historyState = ref.read(downloadHistoryProvider);
      final now = DateTime.now();
      final stale = <String>[];
      final hasActiveDownloads = activeDownloadIds.isNotEmpty;
      final queueItems = ref.read(downloadQueueLookupProvider).byItemId;
      _completionBridge.forEach((id, item) {
        final queued = queueItems[id];
        final historyItem = historyState.completedDownload(item);
        final historyId = historyItem?.id ?? id;
        final landed = loaded.byId.containsKey('dl_$historyId');
        final addedAt = _completionBridgeAt[id];
        final expired =
            addedAt == null || now.difference(addedAt).inSeconds >= 6;
        if (shouldRetainCompletionBridge(
          queueItemExists: queued != null,
          isRequeued:
              queued != null && queued.status != DownloadStatus.completed,
          hasActiveDownloads: hasActiveDownloads,
          libraryRowLanded: landed,
          hasHistoryItem: historyItem != null,
          expired: expired,
        )) {
          // Keep completed tracks pinned while their batch is active or their
          // persisted History row is still waiting for the paged Library.
          pinned.add((
            item: item,
            history: historyItem,
            navigationIndex: historyItem == null
                ? null
                : bridgeHistoryItems.length,
          ));
          if (historyItem != null) bridgeHistoryItems.add(historyItem);
        } else {
          // Re-queued items are represented by the live row; landed items by
          // the normal Library row; unpersisted bridges retain a short grace.
          stale.add(id);
        }
      });
      if (stale.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          var changed = false;
          for (final id in stale) {
            if (_completionBridge.remove(id) != null) changed = true;
            _completionBridgeAt.remove(id);
            _bridgePrecacheStarted.remove(id);
          }
          if (changed) _setState(() {});
        });
      }
      for (final row in pinned) {
        final historyItem = row.history;
        if (historyItem == null || !_bridgePrecacheStarted.add(row.item.id)) {
          continue;
        }
        final coverUrl = historyItem.coverUrl;
        final embeddedPath = _resolveDownloadedEmbeddedCoverPath(
          historyItem.filePath,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          try {
            // Decode at the same extent the grid cell renders with
            // (queue_tab_item_widgets cacheSize) so the precache shares the
            // cell's cache entry; embedded covers can be 3000x3000 and a
            // full-res decode evicts the whole low-RAM image cache.
            final targetSize = _songCoverCacheWidth(context);
            if (embeddedPath != null) {
              precacheCoverImage(context, embeddedPath, cacheWidth: targetSize);
            }
            if (coverUrl != null && coverUrl.isNotEmpty) {
              precacheImage(
                ResizeImage(
                  cachedCoverImageProvider(coverUrl, width: targetSize),
                  width: targetSize,
                ),
                context,
              );
            }
          } catch (_) {}
        });
      }
    }

    // Tracks pinned as completion-bridge cells render in the lead zone;
    // hide their history rows so they don't appear twice.
    var visible = loaded;
    if (pinned.isNotEmpty) {
      final pinnedHistoryIds = <String>{
        for (final row in pinned) 'dl_${row.history?.id ?? row.item.id}',
      };
      final unpinned = loaded.unpinned;
      if (unpinned != null && setEquals(unpinned.$1, pinnedHistoryIds)) {
        visible = unpinned.$2;
      } else {
        visible = _LoadedSongs(
          allFilteredUnifiedItems
              .where((item) => !pinnedHistoryIds.contains(item.id))
              .toList(growable: false),
        );
        loaded.unpinned = (pinnedHistoryIds, visible);
      }
    }
    final filteredUnifiedItems = visible.items;

    final navigation = visible.navigation(bridgeHistoryItems);
    VoidCallback openAction(UnifiedLibraryItem item) =>
        _libraryItemOpenAction(item, navigation);

    final leadCount = activeDownloadIds.length + pinned.length;
    // The tab-root Library keeps Songs to songs: collections live on the
    // Playlists page. Section pages opened from Mornye keep them inline.
    final rootLibrary = widget.librarySection == null;
    // A Mornye computer's Songs table is songs alone as well: its
    // collections lead All Playlists.
    final desktopSections =
        context.isMornye && isDesktopPlatform && !rootLibrary;
    // So is a phone's and a tablet's.
    final mornyeSongs = _mornyeSongs(context);
    final collectionEntries =
        filterMode == 'all' && !rootLibrary && !context.isMornye
        ? [
            ..._specialCollectionEntries(collectionState),
            for (var i = 0; i < collectionState.playlistCount; i++)
              _CollectionEntry.playlist(i),
          ]
        : const <_CollectionEntry>[];
    final collectionCount = collectionEntries.length;
    final specialEntries =
        filterMode == 'playlists' && (rootLibrary || context.isMornye)
        ? _specialCollectionEntries(collectionState)
        : const <_CollectionEntry>[];
    // Material lists group rows under pinned sections.
    final sectioned = rootLibrary && !context.isMornye;
    // The striped table keeps its tools in the toolbar.
    final songsTable = _songsTableLayout(context, filterMode);
    final stripedTable =
        songsTable &&
        (filteredUnifiedItems.isNotEmpty ||
            leadCount > 0 ||
            collectionCount > 0);

    // Indexes into collectionState.playlists, name-filtered by the search
    // query, for the 'playlists' view.
    final List<int> playlistIndexes;
    if (filterMode == 'playlists') {
      final query = _searchQuery.trim().toLowerCase();
      final sort = (
        pageRef.watch(playlistSortProvider),
        pageRef.watch(playlistOrderProvider),
      );
      if (identical(_playlistIndexesSource, collectionState.playlists) &&
          _playlistIndexesQuery == query &&
          _playlistIndexesSort == sort) {
        playlistIndexes = _playlistIndexesCache;
      } else {
        final playlists = collectionState.playlists;
        final places = {
          for (final (index, playlist) in playlists.indexed) playlist.id: index,
        };
        final built = [
          for (final playlist in sortPlaylists(playlists, sort.$1, sort.$2))
            if (query.isEmpty || playlist.name.toLowerCase().contains(query))
              places[playlist.id]!,
        ];
        _playlistIndexesSource = playlists;
        _playlistIndexesQuery = query;
        _playlistIndexesSort = sort;
        _playlistIndexesCache = built;
        playlistIndexes = built;
      }
    } else {
      playlistIndexes = const <int>[];
    }

    // A computer sets playlists in the album grid's columns and margin.
    final desktopPlaylistGrid = desktopSections;
    final folderPlaylists = filterMode == 'playlists' && localLibraryEnabled
        ? pageRef.watch(folderPlaylistsProvider).value ??
              const <FolderPlaylist>[]
        : const <FolderPlaylist>[];
    final filePlaylists = filterMode == 'playlists' && !_isPlaylistSelectionMode
        ? folderPlaylists
              .where(
                (file) => file.name.toLowerCase().contains(
                  _searchQuery.trim().toLowerCase(),
                ),
              )
              .toList()
        : const <FolderPlaylist>[];
    final playlistCount = playlistIndexes.length + filePlaylists.length;
    final gridCount = specialEntries.length + playlistCount;

    // Wishlist, Loved and Favorite artists lead the playlists grid.
    Widget playlistGridCell(BuildContext context, int index) {
      if (index < specialEntries.length) {
        final entry = specialEntries[index];
        return KeyedSubtree(
          key: ValueKey('plgrid_special_${entry.type.name}'),
          child: _buildAllTabGridCollectionItem(
            context: context,
            colorScheme: colorScheme,
            entry: entry,
            collectionState: collectionState,
            pocket: covers,
          ),
        );
      }
      final listIndex = index - specialEntries.length;
      if (listIndex >= playlistIndexes.length) {
        final file = filePlaylists[listIndex - playlistIndexes.length];
        return _buildCollectionGridItem(
          context: context,
          colorScheme: colorScheme,
          icon: Icons.folder_outlined,
          iconBgColor: colorScheme.primary,
          pocket: covers
              ? (front) => PocketCell(songs: const [], front: front)
              : null,
          title: file.name,
          countLabel: '${file.source.displayName} / ${file.relativePath}',
          onTap: () => pushPage<void>(
            context,
            (_) => FolderPlaylistScreen(playlist: file),
          ),
        );
      }
      final playlistIndex = playlistIndexes[listIndex];
      return KeyedSubtree(
        key: ValueKey('plgrid_${collectionState.playlists[playlistIndex].id}'),
        child: _buildAllTabGridCollectionItem(
          context: context,
          colorScheme: colorScheme,
          entry: _CollectionEntry.playlist(playlistIndex),
          collectionState: collectionState,
          pocket: covers,
        ),
      );
    }

    Widget leadCell(int index, {bool grid = false}) {
      final String key;
      final Widget child;
      if (index < activeDownloadIds.length) {
        // Newest first, without copying the entire queue on each build.
        final id = activeDownloadIds[activeDownloadIds.length - 1 - index];
        key = id;
        child = _QueueItemSliverRow(
          key: grid ? ValueKey('dlgrid_$id') : null,
          itemId: id,
          colorScheme: colorScheme,
          itemBuilder: grid ? _buildDownloadGridItem : _buildQueueItem,
        );
        if (grid) return child;
      } else {
        final row = pinned[index - activeDownloadIds.length];
        key = 'bridge_${row.item.id}';
        child = _buildBridgeItem(
          context,
          row.item,
          colorScheme,
          row.history,
          grid: grid,
          navigation: navigation,
          navigationIndex: row.navigationIndex,
        );
        if (grid) {
          return KeyedSubtree(key: ValueKey('dlgrid_$key'), child: child);
        }
      }
      // Sectioned lists and desktop tables keep the active downloads as
      // their own run.
      final runLength = isDesktopPlatform || (rootLibrary && !context.isMornye)
          ? leadCount
          : leadCount + filteredUnifiedItems.length;
      return TrackCardSegment.at(
        key: ValueKey('dllist_$key'),
        index: index,
        count: runLength,
        child: child,
      );
    }

    // Songs drag onto playlists; singles do not.
    final playlistDrag = filterMode == 'all';
    // A slide keeps up with songs that load while it scrolls.
    if (_slideSelect.isActive && _slideSelectFilter == filterMode) {
      _slideSelectItemIds = visible.order;
    }
    PinnedRowLayout? songLayout() {
      // Downloads and collection shortcuts have independent row heights.
      if (leadCount != 0 || collectionCount != 0) return null;
      return (
        items: filteredUnifiedItems,
        style: (
          Theme.of(context),
          Localizations.localeOf(context),
          Directionality.of(context),
          MediaQuery.textScalerOf(context),
          MediaQuery.boldTextOf(context),
          _sortMode,
          _libraryQualityLabelMode,
          _isSelectionMode,
        ),
      );
    }

    Widget trackTile(UnifiedLibraryItem item, {required bool grid, int? at}) {
      // The first hold, and a hold on a selected song, drags to a playlist;
      // any other hold selects and follows the finger over more songs. On a
      // computer the mouse drags without a hold, and a hold only selects.
      final dragsToPlaylist =
          playlistDrag &&
          !isDesktopPlatform &&
          (!_isSelectionMode || _selectedIds.contains(item.id));
      final tile = _buildUnifiedLibraryItem(
        context,
        item,
        colorScheme,
        grid: grid,
        gridIndex: at,
        open: openAction(item),
        libraryItems: filteredUnifiedItems,
        onLongPress: dragsToPlaylist
            ? null
            : playlistDrag && isDesktopPlatform
            ? () => _selectDraggedTrack(item, filteredUnifiedItems)
            : () => _holdToSelect(filterMode, item, filteredUnifiedItems),
      );
      return DragSelectItem(
        controller: _slideSelect,
        id: item.id,
        child: isDesktopPlatform
            ? SongDragSource(
                drag: SongDrag.libraryRow(
                  item.id,
                  songs: visible.byId,
                  selectedIds: _selectedIds,
                ),
                child: tile,
              )
            : !playlistDrag
            ? tile
            : LibraryPlaylistDragSource<UnifiedLibraryItem>(
                data: item,
                enabled: dragsToPlaylist,
                onSelect: () => _selectDraggedTrack(item, filteredUnifiedItems),
                onDragStarted: _startLibraryTrackDrag,
                onDragEnd: _endLibraryTrackDrag,
                onDragUpdate: _playlistShelf(context)
                    ? (at) => _carriedSongs.value = at
                    : null,
                overFinger: _playlistShelf(context),
                feedbackBuilder: _buildDragFeedback(item),
                child: tile,
              ),
      );
    }

    Widget listTile(BuildContext rowContext, int index) {
      final item = filteredUnifiedItems[index];
      final measure = PinnedSectionSliverList.measurementsOf(rowContext);
      if (!_isSelectionMode && measure != null) {
        // The geometry of _buildUnifiedLibraryItem's row.
        final phone = _touchLibrary(context);
        return TrackCard.measureLibraryRow(
          title: item.trackName,
          dense: phone,
          leadingSize: phone ? materialRowCoverSize : null,
          subtitle: _librarySongSubtitle(
            context,
            item,
            colorScheme,
            measure: measure,
          ),
        );
      }
      return trackTile(item, grid: false);
    }

    // A hold that starts a selection keeps the tools and the banner, as
    // they were, until it lifts.
    final toolsUp = !_isSelectionMode || _foldWaitsForDrag;
    // Songs, not Singles, offer Shuffle while the tools show. Another app
    // takes one song at a time, so there is nothing to shuffle there.
    final showShuffle =
        filterMode == 'all' &&
        toolsUp &&
        pageRef.watch(playerUiEnabledProvider);
    void shuffleSongs() => _shuffleLibrarySongs(
      allFilteredUnifiedItems,
      complete: allFilteredUnifiedItems.length >= totalTrackCount,
    );

    final albumsCountRow = filterMode == 'albums' && orderedAlbums.isNotEmpty;
    final albumsFilterRow =
        filterMode == 'albums' &&
        !covers &&
        !albumsCountRow &&
        (_activeFilterCount > 0 ||
            ref.read(downloadHistoryProvider).totalCount > 0 ||
            (ref.read(settingsProvider).localLibraryEnabled &&
                ref.read(localLibraryProvider).totalCount > 0));
    final tracksFilterRow =
        (filterMode == 'all' || filterMode == 'singles') &&
        !covers &&
        !songsTable &&
        !mornyeSongs &&
        totalTrackCount == 0 &&
        // Songs read before their count get the count's row instead.
        (allFilteredUnifiedItems.isEmpty
            ? _activeFilterCount > 0
            : !isPageLoading);

    Widget trackCountHeader() => SliverToBoxAdapter(
      child: _countHeaderRow(
        context,
        context.l10n.queueTrackCount(totalTrackCount),
        [
          // Material keeps Shuffle with the page's tools; Mornye shows its
          // capsule above this row. Material folds them while songs are
          // picked.
          if (rootLibrary && toolsUp)
            ..._buildLibraryTools(
              context,
              viewMode: historyViewMode,
              onShuffle: showShuffle && !context.isMornye ? shuffleSongs : null,
            )
          else if (toolsUp) ...[
            if (showShuffle && !context.isMornye)
              _buildLibraryShuffleButton(context, onPressed: shuffleSongs),
            _buildFilterButton(context),
          ],
          // The root Library creates playlists from the Playlists page.
          if (!rootLibrary && toolsUp && filteredUnifiedItems.isNotEmpty)
            ExpressiveButton(
              text: true,
              onPressed: () => _showCreatePlaylistDialog(context),
              icon: const Icon(Icons.add, size: 20),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: Text(context.l10n.collectionCreatePlaylist),
            ),
        ],
        toolsShown: toolsUp,
      ),
    );

    // A thumb sweep can jump an entire viewport every frame. Build only
    // visible grid cells while held, then resume prefetching on release.
    // Keep the same slivers so neither change rebuilds a visible card.
    Widget scrollView({required List<Widget> slivers}) {
      return Builder(
        builder: (context) => CustomScrollView(
          keyboardDismissBehavior: searchedListKeyboard,
          scrollCacheExtent:
              historyViewMode == 'grid' &&
                  LibraryFastScroller.draggingOf(context)
              ? const ScrollCacheExtent.pixels(0)
              : null,
          slivers: slivers,
        ),
      );
    }

    // Collections, then downloads under way, then the songs.
    SliverChildDelegate songCells() => SliverChildBuilderDelegate((
      context,
      index,
    ) {
      if (index < collectionCount) {
        return _buildAllTabGridCollectionItem(
          context: context,
          colorScheme: colorScheme,
          entry: collectionEntries[index],
          collectionState: collectionState,
          filteredUnifiedItems: filteredUnifiedItems,
        );
      }
      final afterCollections = index - collectionCount;
      if (afterCollections < leadCount) {
        return leadCell(afterCollections, grid: true);
      }
      final trackIndex = afterCollections - leadCount;
      if (trackIndex < filteredUnifiedItems.length) {
        final item = filteredUnifiedItems[trackIndex];
        return KeyedSubtree(
          key: ValueKey(item.id),
          child: DesktopGridCell(
            id: item.id,
            child: trackTile(item, grid: true, at: index),
          ),
        );
      }
      return const SizedBox.shrink();
    }, childCount: leadCount + collectionCount + filteredUnifiedItems.length);

    Widget albumCell(BuildContext context, int index) =>
        switch (orderedAlbums[index]) {
          final _GroupedAlbum album => KeyedSubtree(
            key: ValueKey(album.key),
            child: _buildAlbumGridItem(context, album, colorScheme, index),
          ),
          final _GroupedLocalAlbum album => KeyedSubtree(
            key: ValueKey('local_${album.key}'),
            child: _buildLocalAlbumGridItem(context, album, colorScheme, index),
          ),
        };

    final counted =
        totalTrackCount > 0 &&
        filterMode == 'all' &&
        !songsTable &&
        !mornyeSongs &&
        !covers;
    // The page's first read, or one in another order. Collections wait for the
    // songs under them, and both for the rows a count puts over them.
    final reading =
        isPageLoading &&
        leadCount + gridCount == 0 &&
        (filteredUnifiedItems.isEmpty && orderedAlbums.isEmpty ||
            filterMode == 'all' &&
                !covers &&
                !songsTable &&
                totalTrackCount == 0);
    Widget loadingMark() => Padding(
      padding: EdgeInsets.fromLTRB(edge, 12, edge, 8),
      child: Center(
        child: AppLoadingIndicator(
          size: 22,
          strokeWidth: 2,
          color: colorScheme.primary,
        ),
      ),
    );
    // Fades the page's list in once it is read or takes another form. A
    // quick read shows no mark first.
    Widget arriving(Widget Function() list) => LoadedSliverFadeIn(
      key: const ValueKey('library-list'),
      loading: reading,
      loadingDelay: loadingMarkDelay,
      form: filterMode == 'albums' ? null : historyViewMode,
      sliver: reading ? SliverToBoxAdapter(child: loadingMark()) : list(),
    );

    final content = scrollView(
      slivers: [
        if (rootLibrary &&
            !covers &&
            (filterMode == 'albums' || filterMode == 'singles'))
          SliverToBoxAdapter(child: _buildAlbumsModeToggle(context)),

        // Rewind lives with the listening history it replays. Material folds
        // it away while songs are picked instead of dropping it in a frame.
        if (rootLibrary &&
            filterMode == 'all' &&
            _searchQuery.isEmpty &&
            !context.isMornye &&
            (!_isSelectionMode || materialRefreshedLayout(context)) &&
            listeningStatisticsEnabled)
          SliverToBoxAdapter(
            child: FoldAway(
              // A computer keeps it, so the rows stay under the pointer.
              shown: toolsUp || isDesktopPlatform,
              child: ListeningRewindBanner(
                margin: EdgeInsets.fromLTRB(edge, 8, edge, 4),
              ),
            ),
          ),

        if (mornyeSongs &&
            totalTrackCount > 0 &&
            pageRef.watch(playerUiEnabledProvider))
          _restsWhilePicking(
            context,
            _mornyeSongButtons(
              context,
              songs: filteredUnifiedItems,
              onShuffle: shuffleSongs,
            ),
          ),
        // The rows over the list fade in with it.
        if (!covers)
          LoadedSliverFadeIn(
            key: const ValueKey('library-head'),
            loading: !counted && !albumsCountRow,
            sliver: SliverMainAxisGroup(
              slivers: [
                // Closes its room while songs are picked, so they slide.
                if (counted && context.isMornye)
                  SliverToBoxAdapter(
                    child: RoomSwitcher(
                      child: showShuffle
                          ? _buildLibraryShuffleButton(
                              context,
                              onPressed: shuffleSongs,
                            )
                          : null,
                    ),
                  ),
                if (counted) trackCountHeader(),
                if (albumsCountRow)
                  SliverToBoxAdapter(
                    child: _countHeaderRow(
                      context,
                      context.l10n.queueAlbumCount(counts.albumCount),
                      [
                        if (rootLibrary)
                          ..._buildLibraryTools(context)
                        else
                          _buildFilterButton(context),
                      ],
                    ),
                  ),
              ],
            ),
          ),

        if (albumsCountRow && _filterMetadata == incompleteAlbumFilter)
          SliverToBoxAdapter(
            child: Padding(
              // The button's own margin lines its text up with the covers.
              padding: EdgeInsetsDirectional.only(start: edge - 12, bottom: 8),
              child: const Align(
                alignment: AlignmentDirectional.centerStart,
                child: AlbumGapFillButton(),
              ),
            ),
          ),

        if (albumsFilterRow)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(edge, 8, edge, 8),
              child: Row(
                children: [const Spacer(), _buildFilterButton(context)],
              ),
            ),
          ),

        if (tracksFilterRow)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(edge, 8, edge, 8),
              child: Row(
                children: [
                  const Spacer(),
                  if (!_isSelectionMode) _buildFilterButton(context),
                ],
              ),
            ),
          ),

        // Stays without downloads, so the heading opens and folds away.
        if (filterMode == 'all' &&
            (hasQueueItems || widget.librarySection == null))
          _buildQueueHeaderSliver(context, colorScheme),

        if (albumsCountRow || (filterMode == 'albums' && reading))
          arriving(
            () => covers
                ? _coverGrid(
                    context,
                    mode: 'albums',
                    columns: _columnsOf('albums'),
                    delegate: SliverChildBuilderDelegate(
                      albumCell,
                      childCount: orderedAlbums.length,
                    ),
                  )
                : SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: edge),
                    sliver: AnimatedLibrarySliverGrid(
                      maxCrossAxisExtent:
                          _QueueTabState._libraryGridDefaultExtent,
                      extentListenable: _libraryGridExtent,
                      extentScale: 1.45,
                      minExtent: 150,
                      maxExtent: 300,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.72,
                      delegate: SliverChildBuilderDelegate(
                        albumCell,
                        childCount: orderedAlbums.length,
                      ),
                    ),
                  ),
          ),

        if (filterMode == 'playlists' && reading)
          arriving(() => const SliverToBoxAdapter()),
        if (filterMode == 'playlists' && gridCount > 0 && desktopPlaylistGrid)
          // Create playlist sits in the toolbar there, and no count leads.
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              DesktopAlbumGrid.edge + wideListInset(context),
              30,
              DesktopAlbumGrid.edge + wideListInset(context),
              0,
            ),
            sliver: SliverDesktopAlbumGrid(
              itemCount: gridCount,
              itemBuilder: playlistGridCell,
            ),
          )
        else if (filterMode == 'playlists' && gridCount > 0 && covers)
          _coverGrid(
            context,
            columns: _playlistColumns(context),
            headroom: pocketHeadroom,
            delegate: SliverChildBuilderDelegate(
              playlistGridCell,
              childCount: gridCount,
            ),
          )
        else if (filterMode == 'playlists' && gridCount > 0) ...[
          SliverToBoxAdapter(
            child: _countHeaderRow(
              context,
              // With Loved and Wishlist leading the grid, count every tile as
              // the tab does.
              specialEntries.isEmpty
                  ? context.l10n.queuePlaylistCount(playlistCount)
                  : context.l10n.itemCount(gridCount),
              [
                // Hidden while selecting, but its room stays: the cards
                // under the row do not jump up.
                Visibility(
                  visible: !_isPlaylistSelectionMode,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: materialPhoneLayout(context)
                      ? _phoneTools(context, [
                          ..._playlistOrderTools(context),
                          ToolButton(
                            icon: const AppIcon(Icons.add),
                            tooltip: context.l10n.collectionCreatePlaylist,
                            onPressed: (_) =>
                                _showCreatePlaylistDialog(context),
                          ),
                        ])
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ..._plainTools(_playlistOrderTools(context)),
                            ExpressiveButton(
                              text: true,
                              onPressed: () =>
                                  _showCreatePlaylistDialog(context),
                              icon: const Icon(Icons.add, size: 20),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: Text(
                                context.l10n.collectionCreatePlaylist,
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: edge),
            sliver: AnimatedLibrarySliverGrid(
              maxCrossAxisExtent: _QueueTabState._libraryGridDefaultExtent,
              extentListenable: _libraryGridExtent,
              onWheelZoom: _libraryGridWheel(context),
              extentScale: 1.45,
              minExtent: 150,
              maxExtent: 300,
              mainAxisSpacing: _mornyeTiles(context)
                  ? mornyeTileGap - 4
                  : materialRefreshedLayout(context)
                  ? 20
                  : 12,
              crossAxisSpacing: _mornyeTiles(context) ? mornyeTileGap : 12,
              childAspectRatio: 0.72,
              captionExtent: _playlistGridCaption(context),
              delegate: SliverChildBuilderDelegate(
                playlistGridCell,
                childCount: gridCount,
              ),
            ),
          ),
        ],

        if (filterMode == 'singles') ...[
          if (totalTrackCount > 0 && !songsTable && !covers) trackCountHeader(),
          _buildQueueHeaderSliver(context, colorScheme),
        ],

        // Songs list collections first; singles hide an empty track list.
        if (filterMode == 'all' ||
            (filterMode == 'singles' &&
                (filteredUnifiedItems.isNotEmpty || leadCount > 0 || reading)))
          arriving(() {
            if (mornyeSongs) {
              return _mornyeSongList(
                context,
                songs: visible,
                openAction: openAction,
              );
            }
            if (historyViewMode == 'grid') {
              return DesktopGridKeys(
                order: () => visible.order,
                selectedIds: _selectedIds,
                onSelect: _applyDesktopClick,
                isCurrent: (index) {
                  final key = libraryPlaybackKey(filteredUnifiedItems[index]);
                  return ref.read(mediaItemPlaybackUiProvider(key)).isCurrent;
                },
                sliver: covers
                    ? _coverGrid(
                        context,
                        mode: 'songs',
                        columns: _columnsOf('songs'),
                        delegate: songCells(),
                      )
                    : SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: edge),
                        sliver: AnimatedLibrarySliverGrid(
                          maxCrossAxisExtent:
                              _QueueTabState._libraryGridDefaultExtent,
                          extentListenable: _libraryGridExtent,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.66,
                          delegate: songCells(),
                        ),
                      ),
              );
            }
            if (isDesktopPlatform &&
                (filteredUnifiedItems.isNotEmpty ||
                    leadCount > 0 ||
                    collectionCount > 0)) {
              // Desktop lists songs in the sortable table, with the collections
              // and active downloads leading it.
              return _buildLibrarySongTable(
                context,
                filterMode: filterMode,
                songs: visible,
                leadCount: collectionCount + leadCount,
                leadBuilder: (index) => index < collectionCount
                    ? _buildAllTabListCollectionItem(
                        context: context,
                        colorScheme: colorScheme,
                        entry: collectionEntries[index],
                        collectionState: collectionState,
                        filteredUnifiedItems: filteredUnifiedItems,
                      )
                    : leadCell(index - collectionCount),
                openAction: openAction,
              );
            }
            if (sectioned) {
              return _buildSectionedTrackSlivers(
                context: context,
                items: filteredUnifiedItems,
                rowLayout: songLayout(),
                leadCount: leadCount,
                leadBuilder: leadCell,
                rowBuilder: listTile,
              );
            }
            return SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
              sliver: PinnedSectionSliverList(
                headerIndexes: const [],
                rowLayout: songLayout(),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    if (index < collectionCount) {
                      return _buildAllTabListCollectionItem(
                        context: context,
                        colorScheme: colorScheme,
                        entry: collectionEntries[index],
                        collectionState: collectionState,
                        filteredUnifiedItems: filteredUnifiedItems,
                      );
                    }
                    final afterCollections = index - collectionCount;
                    if (afterCollections < leadCount) {
                      return leadCell(afterCollections);
                    }
                    final trackIndex = afterCollections - leadCount;
                    if (trackIndex < filteredUnifiedItems.length) {
                      final item = filteredUnifiedItems[trackIndex];
                      return TrackCardSegment.at(
                        key: ValueKey(item.id),
                        index: afterCollections,
                        count: leadCount + filteredUnifiedItems.length,
                        child: listTile(context, trackIndex),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                  childCount:
                      leadCount + collectionCount + filteredUnifiedItems.length,
                ),
              ),
            );
          }),

        if (!hasQueueItems &&
            totalTrackCount == 0 &&
            !albumsCountRow &&
            (filterMode != 'playlists' || gridCount == 0) &&
            !isPageLoading)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _buildEmptyState(context, colorScheme, filterMode),
          )
        // A spinner would break the stripes; more rows simply follow. A list
        // read again in place says nothing.
        else if (!stripedTable)
          SliverToBoxAdapter(
            child: ValueListenableBuilder(
              valueListenable: _loadingMore,
              builder: (_, loadingMore, _) => loadingMore
                  ? loadingMark()
                  : mornyeSongs &&
                        filteredUnifiedItems.isNotEmpty &&
                        filteredUnifiedItems.length >= totalTrackCount
                  ? _mornyeSongsFooter(context, filteredUnifiedItems)
                  : const SizedBox.shrink(),
            ),
          ),

        // Empty stripes run on below the table's last song.
        if (stripedTable)
          SelectionBarRoom(
            selecting: _isSelectionMode || _isPlaylistSelectionMode,
            base: _isSelectionMode ? 100 : 16,
            builder: (context, room) => SliverTrackTableFill(
              rowCount: filteredUnifiedItems.length,
              minExtent: room + context.navBarBottomInset,
            ),
          )
        else ...[
          if (hasQueueItems ||
              totalTrackCount > 0 ||
              albumsCountRow ||
              (filterMode == 'playlists' &&
                  (playlistIndexes.isNotEmpty || specialEntries.isNotEmpty)))
            SliverToBoxAdapter(
              child: SelectionBarRoom(
                selecting: _isSelectionMode || _isPlaylistSelectionMode,
                base: _isSelectionMode ? 100 : 16,
                builder: (_, room) => SizedBox(height: room),
              ),
            ),
          const NavBarSliverSpacer(),
        ],
      ],
    );

    // The fast scroller follows the loaded rows. Near-end notifications load
    // the next page while a drag continues.
    final albumCount = orderedAlbums.length;
    String? labelAt(double fraction) {
      if (filterMode == 'albums') {
        if (albumCount == 0) return null;
        final index = (fraction * (albumCount - 1)).round();
        final (name, artist, added) = switch (orderedAlbums[index]) {
          final _GroupedAlbum album => (
            album.albumName,
            album.artistName,
            album.latestDownload,
          ),
          final _GroupedLocalAlbum album => (
            album.albumName,
            album.artistName,
            album.latestScanned,
          ),
        };
        return _albumSectionLabel(
          context,
          album: name,
          artist: artist,
          added: added,
        );
      }
      if (filterMode != 'all' && filterMode != 'singles') return null;
      final rows = collectionCount + leadCount + filteredUnifiedItems.length;
      if (rows == 0) return null;
      final itemIndex =
          (fraction * (rows - 1)).round() - collectionCount - leadCount;
      if (itemIndex < 0 || itemIndex >= filteredUnifiedItems.length) {
        return null;
      }
      return _trackSectionLabel(context, filteredUnifiedItems[itemIndex]);
    }

    final scrollAwareContent = NotificationListener<ScrollNotification>(
      onNotification: (notification) => _handleLibraryScrollNotification(
        notification: notification,
        filterMode: filterMode,
      ),
      child: mornyeSongs
          ? _mornyeSongsScroller(context, content)
          : _libraryPageScroller(labelAt: labelAt, child: content),
    );

    // Without a grid the listener stays, so the page keeps its state as it
    // loads or takes another form.
    if (covers) {
      return _pinchCovers(
        filterMode,
        enabled: switch (filterMode) {
          'albums' => albumsCountRow,
          'playlists' => false,
          _ => historyViewMode == 'grid',
        },
        child: scrollAwareContent,
      );
    }
    return TwoFingerPinchListener(
      enabled: historyViewMode == 'grid',
      onStart: _handleLibraryGridPinchStart,
      onUpdate: _handleLibraryGridPinchUpdate,
      onEnd: _handleLibraryGridPinchEnd,
      child: scrollAwareContent,
    );
  }

  Future<void> _showClearAllDialog(
    BuildContext context,
    WidgetRef ref,
    ColorScheme colorScheme,
  ) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppAlertDialog(
        title: Text(context.l10n.queueClearAll),
        content: Text(context.l10n.queueClearAllMessage),
        actions: [
          AppDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.l10n.dialogCancel),
          ),
          AppDialogAction(
            filled: true,
            isDestructive: true,
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: colorScheme.error),
            child: Text(context.l10n.dialogClear),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      ref.read(downloadQueueProvider.notifier).clearAll();
    }
  }

  Widget _buildEmptyState(
    BuildContext context,
    ColorScheme colorScheme,
    String filterMode,
  ) {
    // Filters that hide everything say so, whatever the Library holds.
    if (filterMode != 'playlists' && _activeFilterCount > 0) {
      return EmptyState(
        icon: Icons.filter_list,
        title: context.l10n.libraryFiltersNoMatch,
        message: context.l10n.libraryFiltersNoMatchMessage,
        action: ExpressiveButton(
          onPressed: _clearFilters,
          child: Text(context.l10n.libraryClearFilters),
        ),
      );
    }

    final nothingYet = _buildNothingYetState(context, filterMode);
    if (filterMode == 'playlists' ||
        !ref.read(settingsProvider).localLibraryEnabled) {
      return nothingYet;
    }
    // A first scan, or a failed one, explains a Library with no songs.
    return Consumer(
      builder: (context, ref, _) {
        final historyEmpty = ref.watch(
          downloadHistoryProvider.select((s) => s.totalCount == 0),
        );
        final scan = ref.watch(
          localLibraryProvider.select(
            (s) => (
              empty: s.totalCount == 0,
              scanning: s.isScanning,
              finalizing: s.scanIsFinalizing,
              paused: s.scanIsPaused,
              progress: s.scanProgress.round(),
              total: s.scanTotalFiles,
              scanned: s.scannedFiles,
              failed: s.sources.any(
                (source) =>
                    source.enabled &&
                    (source.lastScanError?.trim().isNotEmpty ?? false),
              ),
            ),
          ),
        );
        if (!historyEmpty || !scan.empty) return nothingYet;
        if (scan.scanning) {
          return EmptyState(
            icon: Icons.sync,
            title: context.l10n.libraryScanning,
            message: scan.finalizing
                ? context.l10n.libraryScanFinalizing
                : scan.total > 0
                ? context.l10n.libraryScanProgress(
                    '${scan.progress}',
                    scan.total,
                  )
                : scan.paused
                ? context.l10n.libraryScanPaused
                : scan.scanned > 0
                ? '${scan.scanned} ${context.l10n.libraryFilesUnit(scan.scanned)}'
                : null,
          );
        }
        if (scan.failed) {
          return EmptyState(
            icon: Icons.error_outline,
            title: context.l10n.libraryScanFailedEmpty,
            message: context.l10n.libraryScanFailedEmptyMessage,
            action: ExpressiveButton(
              onPressed: () => _openFolderSettings(context),
              child: Text(context.l10n.libraryOpenSettings),
            ),
          );
        }
        return nothingYet;
      },
    );
  }

  /// The empty page of a Library with nothing of [filterMode]'s kind.
  Widget _buildNothingYetState(BuildContext context, String filterMode) {
    String message;
    String subtitle;
    IconData icon;

    switch (filterMode) {
      case 'albums':
        message = context.l10n.queueEmptyAlbums;
        subtitle = context.l10n.queueEmptyAlbumsSubtitle;
        icon = Icons.album;
        break;
      case 'singles':
        message = context.l10n.queueEmptySingles;
        subtitle = context.l10n.queueEmptySinglesSubtitle;
        icon = Icons.music_note;
        break;
      case 'playlists':
        message = context.l10n.collectionNoPlaylistsYet;
        subtitle = context.l10n.queueEmptyPlaylistsSubtitle;
        icon = Icons.queue_music;
        break;
      default:
        message = context.l10n.queueEmptyHistory;
        subtitle = context.l10n.queueEmptyHistorySubtitle;
        icon = Icons.history;
    }

    if (context.isMornye) {
      return EmptyState(
        icon: icon,
        title: message,
        message: subtitle,
        // No playlists: create the first one. Otherwise nothing of this kind
        // is downloaded yet, so the way forward is search.
        action: filterMode == 'playlists'
            ? ExpressiveButton(
                onPressed: () => _showCreatePlaylistDialog(context),
                icon: const Icon(Icons.add),
                child: Text(context.l10n.collectionCreatePlaylist),
              )
            : ExpressiveButton(
                onPressed: () =>
                    ShellNavigationService.requestTab(ShellTab.search),
                icon: const Icon(Icons.search),
                child: Text(context.l10n.mornyeSearch),
              ),
      );
    }

    if (materialPhoneLayout(context) && filterMode != 'playlists') {
      // A phone offers the one way to fill it: a music folder, or a search
      // for songs to download while the local Library is off.
      final local = ref.read(settingsProvider).localLibraryEnabled;
      return EmptyState(
        icon: switch (filterMode) {
          'albums' => Icons.album_outlined,
          'singles' => icon,
          _ => Icons.music_note_outlined,
        },
        title: switch (filterMode) {
          'albums' => context.l10n.libraryEmptyAlbumsTitle,
          'singles' => message,
          _ => context.l10n.libraryEmptySongsTitle,
        },
        message: filterMode == 'singles'
            ? subtitle
            : context.l10n.libraryEmptySongsMessage,
        action: local
            ? ExpressiveButton(
                tonal: true,
                onPressed: () => _openFolderSettings(context),
                icon: const Icon(Icons.create_new_folder_outlined),
                child: Text(context.l10n.libraryOpenSettings),
              )
            : ExpressiveButton(
                tonal: true,
                onPressed: () =>
                    ShellNavigationService.requestTab(ShellTab.search),
                icon: const Icon(Icons.search),
                child: Text(context.l10n.mornyeSearch),
              ),
      );
    }

    // Material names the next step in the copy. Home already sits in the
    // navigation bar, so only creating the first playlist, which the empty
    // Playlists page does not otherwise offer, gets a button.
    return EmptyState(
      icon: icon,
      title: message,
      message: subtitle,
      action: filterMode == 'playlists'
          ? ExpressiveButton(
              tonal: materialPhoneLayout(context),
              onPressed: () => _showCreatePlaylistDialog(context),
              icon: const Icon(Icons.add),
              child: Text(context.l10n.collectionCreatePlaylist),
            )
          : null,
    );
  }

  Widget _buildAlbumGridItem(
    BuildContext context,
    _GroupedAlbum album,
    ColorScheme colorScheme,
    int index,
  ) {
    final cacheWidth = _albumCoverCacheWidth(context);
    return ValueListenableBuilder<int>(
      valueListenable: _embeddedCoverListenable(album.sampleFilePath),
      builder: (context, _, child) {
        final embeddedCoverPath = _resolveDownloadedEmbeddedCoverPath(
          album.sampleFilePath,
        );
        return _buildAlbumGridItemCore(
          context: context,
          index: index,
          pictures: [album.coverUrl],
          embeddedFile: album.sampleFilePath,
          albumKey:
              album.mixedAlbumKey ??
              LibraryDatabase.albumKeyFor(
                album.albumName,
                null,
                album.artistName,
              ),
          albumName: album.albumName,
          artistName: album.artistName,
          trackCount: album.displayTrackCount,
          completeness: album.completeness,
          colorScheme: colorScheme,
          coverWidget: embeddedCoverPath != null
              ? Image.file(
                  File(embeddedCoverPath),
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  cacheWidth: cacheWidth,
                  cacheHeight: cacheWidth,
                  frameBuilder: _touchLibrary(context)
                      ? _fadeInTileCover
                      : null,
                  errorBuilder: (context, error, stackTrace) =>
                      _albumPlaceholder(colorScheme),
                )
              : album.coverUrl != null
              ? CachedCoverImage(
                  imageUrl: album.coverUrl!,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  memCacheWidth: cacheWidth,
                  memCacheHeight: cacheWidth,
                  placeholder: (_, _) => _albumPlaceholder(colorScheme),
                  errorWidget: (_, _, _) => _albumPlaceholder(colorScheme),
                )
              : null,
          badgeIcon: Icons.music_note,
          coverUrl: album.coverUrl,
          pin: HomePin.album(
            source: album.mixedAlbumKey == null ? 'downloaded' : 'mixed',
            albumKey: album.mixedAlbumKey ?? album.key,
            name: album.albumName,
            artist: album.artistName,
            cover: album.coverUrl,
            coverFile: album.sampleFilePath,
          ),
          onTap: () => _navigateToDownloadedAlbum(album),
          onPlay: () => _playDownloadedAlbum(album),
        );
      },
    );
  }

  Widget _buildLocalAlbumGridItem(
    BuildContext context,
    _GroupedLocalAlbum album,
    ColorScheme colorScheme,
    int index,
  ) {
    final cacheWidth = _albumCoverCacheWidth(context);
    return LocalLibraryArtworkBuilder(
      coverPath: album.coverPath,
      filePath: album.sampleFilePath,
      builder: (context, coverPath) => _buildAlbumGridItemCore(
        context: context,
        index: index,
        pictures: [album.coverPath],
        embeddedFile: album.coverPath?.isNotEmpty == true
            ? null
            : album.sampleFilePath,
        albumKey: album.albumKey,
        albumName: album.albumName,
        artistName: album.artistName,
        trackCount: album.displayTrackCount,
        completeness: album.completeness,
        colorScheme: colorScheme,
        coverWidget: coverPath != null
            ? Image.file(
                File(coverPath),
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                cacheWidth: cacheWidth,
                cacheHeight: cacheWidth,
                frameBuilder: _touchLibrary(context) ? _fadeInTileCover : null,
                errorBuilder: (context, error, stackTrace) =>
                    _albumPlaceholder(colorScheme),
              )
            : null,
        badgeIcon: Icons.folder,
        pin: album.albumKey.isEmpty
            ? null
            : HomePin.album(
                source: 'local',
                albumKey: album.albumKey,
                name: album.albumName,
                artist: album.artistName,
                cover: album.coverPath,
                coverFile: album.sampleFilePath,
              ),
        onTap: () => _navigateToLocalAlbum(album),
        onPlay: () => _playLocalAlbum(album),
      ),
    );
  }

  Widget _albumPlaceholder(ColorScheme colorScheme) {
    return Container(
      color: colorScheme.surfaceContainerHighest,
      child: Center(
        child: AppIcon(
          Icons.album,
          color: colorScheme.onSurfaceVariant,
          size: 48,
        ),
      ),
    );
  }

  Widget _buildAlbumGridItemCore({
    required BuildContext context,
    required int index,
    required List<String?> pictures,
    required String? embeddedFile,
    required String albumKey,
    required String albumName,
    required String artistName,
    required int trackCount,
    required ColorScheme colorScheme,
    required Widget? coverWidget,
    required IconData badgeIcon,
    required VoidCallback onTap,
    VoidCallback? onPlay,
    String? coverUrl,
    AlbumCompleteness? completeness,
    HomePin? pin,
  }) {
    final completenessLabel = completeness == null
        ? null
        : completeness.status == 'unknown'
        ? context.l10n.libraryAlbumCompletenessUnknown
        : completeness.expected == null
        ? context.l10n.libraryFilterIncompleteAlbums
        : context.l10n.libraryAlbumMissingTracks(
            completeness.present,
            completeness.expected!,
            completeness.expected! - completeness.present,
          );
    return Semantics(
      button: true,
      label: [
        context.l10n.a11yOpenAlbumByArtistTrackCount(
          albumName,
          artistName,
          trackCount,
        ),
        ?completenessLabel,
      ].join('. '),
      child: DesktopContextMenuRegion(
        touch: true,
        onContextMenu: (position) async {
          final gap = await readLibraryAlbumGap(ref, (
            key: albumKey,
            name: albumName,
            artist: artistName,
          ));
          if (!context.mounted) return;
          await showContextMenu(
            context,
            position: position,
            subject: MenuSubject(
              title: libraryAlbumTitle(context, albumName),
              subtitle: artistName,
              note: context.l10n.tracksCount(trackCount),
              art: pictures.firstOrNull,
              songFile: pin?.coverFile,
              icon: Icons.album,
            ),
            groups: [
              [
                ContextMenuAction(
                  icon: Icons.open_in_new,
                  label: context.l10n.desktopMenuOpen,
                  onSelected: onTap,
                ),
                if (onPlay != null)
                  ContextMenuAction(
                    icon: Icons.play_arrow_rounded,
                    label: context.l10n.tooltipPlay,
                    kind: MenuKind.play,
                    onSelected: onPlay,
                  ),
                if (pin != null) homePinMenuAction(context, ref, pin),
              ],
              albumGapMenuActions(context, ref, gap),
            ],
          );
        },
        child: TvTapTarget(
          // A cell of the pile takes the tap in its own ink.
          onTap: _coverLibrary(context) ? null : onTap,
          child: _coverLibrary(context)
              ? _albumCoverCell(
                  context,
                  index: index,
                  albumName: albumName,
                  artistName: artistName,
                  pictures: pictures,
                  // A grid sample need not be the album's first song.
                  embeddedFile: trackCount == 1 ? embeddedFile : null,
                  coverUrl: coverUrl,
                  completeness: completeness,
                  cover: coverWidget ?? _albumPlaceholder(colorScheme),
                  onTap: onTap,
                  onPlay: onPlay,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child:
                                coverWidget ?? _albumPlaceholder(colorScheme),
                          ),
                          PositionedDirectional(
                            end: 8,
                            bottom: 8,
                            child: Tooltip(
                              message:
                                  completenessLabel ??
                                  context.l10n.tracksCount(trackCount),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AppIcon(
                                      badgeIcon,
                                      size: 12,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      completeness?.badge ?? '$trackCount',
                                      style: TextStyle(
                                        color: colorScheme.onSurfaceVariant,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          DesktopHoverPlayButton(
                            tooltip: context.l10n.tooltipPlay,
                            onPlay: onPlay,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      albumName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    ClickableArtistName(
                      artistName: artistName,
                      coverUrl: coverUrl,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  _LoadedSongs _loadedSongs(String filterMode, List<UnifiedLibraryItem> items) {
    final cached = _loadedSongsByMode[filterMode];
    if (cached != null && identical(cached.items, items)) return cached;
    return _loadedSongsByMode[filterMode] = _LoadedSongs(items);
  }

  _LoadedSongs _songsFor(List<UnifiedLibraryItem> items) {
    for (final loaded in _loadedSongsByMode.values) {
      if (identical(loaded.items, items)) return loaded;
      final visible = loaded.unpinned?.$2;
      if (visible != null && identical(visible.items, items)) return visible;
    }
    return _LoadedSongs(items);
  }

  List<UnifiedLibraryItem> _selectedItemsFromAll(
    List<UnifiedLibraryItem> allItems,
  ) {
    final itemsById = _songsFor(allItems).byId;
    return [for (final id in _selectedIds) ?itemsById[id]];
  }
}

/// What a Library page derives from one list of loaded songs.
class _LoadedSongs {
  _LoadedSongs(this.items);

  final List<UnifiedLibraryItem> items;
  late final order = CatalogTrackOrder([for (final item in items) item.id]);
  late final Map<String, UnifiedLibraryItem> byId = {
    for (final item in items) item.id: item,
  };

  /// The songs without the pinned download rows, by the pinned row ids.
  (Set<String>, _LoadedSongs)? unpinned;

  LibraryMetadataNavigation? _navigation;

  LibraryMetadataNavigation navigation(List<DownloadHistoryItem> pinned) {
    final cached = _navigation;
    if (cached != null && listEquals(cached.pinned, pinned)) return cached;
    return _navigation = LibraryMetadataNavigation(items, pinned);
  }
}
