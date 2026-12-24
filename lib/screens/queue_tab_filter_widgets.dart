part of 'queue_tab.dart';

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
}) => Builder(
  builder: (context) {
    final padding = MediaQuery.paddingOf(context);
    return LibraryFastScroller(
      topPadding: padding.top + kToolbarHeight,
      bottomPadding: padding.bottom,
      labelAt: labelAt,
      child: child,
    );
  },
);

extension _QueueTabFilterWidgets on _QueueTabState {
  /// Ctrl or Cmd with the mouse wheel sizes a cover grid on a Material
  /// computer, as a pinch does.
  ValueChanged<double>? _libraryGridWheel(BuildContext context) =>
      isDesktopPlatform && !context.isMornye ? _handleLibraryGridWheel : null;

  /// [leading] (a wide page's view pills) and the count, if given, at the
  /// start, action buttons at the end, always on one line; on narrow widths
  /// the buttons scale down instead of truncating the count.
  Widget _countHeaderRow(
    BuildContext context,
    String? countText,
    List<Widget> actions, {
    Widget? leading,
    bool? toolsShown,
  }) {
    final edge = 16 + wideListInset(context);
    final tools = Row(mainAxisSize: MainAxisSize.min, children: actions);
    // A phone's tools end on the edge of the boxes under them.
    final phone = materialPhoneLayout(context);
    return Padding(
      // Pills carry 4dp of their gap at the start.
      padding: EdgeInsets.fromLTRB(
        leading == null ? edge : edge - 4,
        8,
        edge,
        phone ? 4 : 8,
      ),
      child: Row(
        children: [
          ?leading,
          if (leading != null && countText != null) const SizedBox(width: 8),
          // A phone's count rolls its changed digits.
          if (countText != null)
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

  /// [_gridCaption] on a Material computer, null elsewhere.
  double? _computerGridCaption(
    BuildContext context,
    double gap,
    TextStyle? title,
    TextStyle? subtitle,
  ) => _computerLibrary(context)
      ? _gridCaption(context, gap, title, subtitle)
      : null;

  /// Room under a phone grid cell's square cover: the 8dp gap, a
  /// `bodyMedium` title, a `bodySmall` line and 4dp to spare.
  double? _phoneGridCaption(BuildContext context) {
    if (!_touchLibrary(context)) return null;
    final text = Theme.of(context).textTheme;
    return _gridCaption(context, 8, text.bodyMedium, text.bodySmall);
  }

  DownloadHistoryItem? _lookupCompletionBridgeHistory(
    DownloadItem item,
    DownloadHistoryState historyState,
    List<DownloadHistoryItem> inMemoryHistoryItems,
  ) {
    final filePath = item.filePath?.trim();
    if (filePath != null && filePath.isNotEmpty) {
      final hit = historyState.getByFilePath(filePath);
      if (hit != null) return hit;
    }
    final byId = historyState.getById(item.id);
    if (byId != null) return byId;
    final trackId = item.track.id.trim();
    if (trackId.isNotEmpty) {
      final byTrack = historyState.getBySpotifyId(trackId);
      if (byTrack != null) return byTrack;
    }
    final isrc = item.track.isrc?.trim();
    if (isrc != null && isrc.isNotEmpty) {
      final byIsrc = historyState.getByIsrc(isrc);
      if (byIsrc != null) return byIsrc;
    }
    return _historyItemForCompletionBridge(item, inMemoryHistoryItems);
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
    required _FilterContentData filterData,
    required bool localLibraryEnabled,
    required LibraryCollectionsState collectionState,
    required bool hasMoreLibrary,
    required bool isPageLoading,
    required List<DownloadHistoryItem> inMemoryHistoryItems,
  }) {
    final showFilteringIndicator = filterData.showFilteringIndicator;
    final filteredGroupedAlbums = filterData.filteredGroupedAlbums;
    final filteredGroupedLocalAlbums = filterData.filteredGroupedLocalAlbums;
    final orderedAlbums = filterData.orderedAlbums;
    final unifiedItems = filterData.unifiedItems;
    final allFilteredUnifiedItems = filterData.filteredUnifiedItems;
    final totalTrackCount = filterData.totalTrackCount;
    final totalAlbumCount = filterData.totalAlbumCount;
    // Controls and grids share the centered column of the track list.
    final edge = 16 + wideListInset(context);

    final activeDownloadIds = !hasQueueItems || filterMode == 'albums'
        ? const <String>[]
        : notCompletedItemIds.reversed.toList(growable: false);

    Map<String, DownloadHistoryItem?> bridgeHistoryById = const {};
    List<String> bridgeIds = const [];
    if (hasQueueItems &&
        filterMode != 'albums' &&
        _completionBridge.isNotEmpty) {
      final historyState = ref.read(downloadHistoryProvider);
      bridgeHistoryById = <String, DownloadHistoryItem?>{
        for (final entry in _completionBridge.entries)
          entry.key: _lookupCompletionBridgeHistory(
            entry.value,
            historyState,
            inMemoryHistoryItems,
          ),
      };
      final libIdSet = _loadedSongs(filterMode, allFilteredUnifiedItems).ids;
      final activeDownloadIdSet = activeDownloadIds.toSet();
      final now = DateTime.now();
      final stale = <String>[];
      final pending = <String>[];
      final hasActiveDownloads = activeDownloadIds.isNotEmpty;
      final queueItems = ref.read(downloadQueueLookupProvider).byItemId;
      _completionBridge.forEach((id, _) {
        final historyItem = bridgeHistoryById[id];
        final historyId = historyItem?.id ?? id;
        final landed = libIdSet.contains('dl_$historyId');
        final addedAt = _completionBridgeAt[id];
        final expired =
            addedAt == null || now.difference(addedAt).inSeconds >= 6;
        if (shouldRetainCompletionBridge(
          queueItemExists: queueItems.containsKey(id),
          isRequeued: activeDownloadIdSet.contains(id),
          hasActiveDownloads: hasActiveDownloads,
          libraryRowLanded: landed,
          hasHistoryItem: historyItem != null,
          expired: expired,
        )) {
          // Keep completed tracks pinned while their batch is active or their
          // persisted History row is still waiting for the paged Library.
          pending.add(id);
        } else {
          // Re-queued items are represented by the live row; landed items by
          // the normal Library row; unpersisted bridges retain a short grace.
          stale.add(id);
        }
      });
      bridgeIds = pending;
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
      final toPrecache = pending
          .where((id) => !_bridgePrecacheStarted.contains(id))
          .toList(growable: false);
      if (toPrecache.isNotEmpty) {
        for (final id in toPrecache) {
          final historyItem = bridgeHistoryById[id];
          if (historyItem == null) continue;
          _bridgePrecacheStarted.add(id);
          final coverUrl = historyItem.coverUrl;
          final embeddedPath = _resolveDownloadedEmbeddedCoverPath(
            historyItem.filePath,
          );
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            try {
              // Decode at the same 200px extent the grid cell renders with
              // (queue_tab_item_widgets cacheSize) so the precache shares the
              // cell's cache entry; embedded covers can be 3000x3000 and a
              // full-res decode evicts the whole low-RAM image cache.
              const targetSize = 200;
              if (embeddedPath != null) {
                precacheCoverImage(
                  context,
                  embeddedPath,
                  cacheWidth: targetSize,
                );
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
    }

    // Tracks pinned as completion-bridge cells render in the lead zone;
    // hide their history rows so they don't appear twice.
    List<UnifiedLibraryItem> filteredUnifiedItems = allFilteredUnifiedItems;
    if (bridgeIds.isNotEmpty) {
      final pinnedHistoryIds = <String>{
        for (final id in bridgeIds) 'dl_${bridgeHistoryById[id]?.id ?? id}',
      };
      final loaded = _loadedSongs(filterMode, allFilteredUnifiedItems);
      final unpinned = loaded.unpinned;
      if (unpinned != null && setEquals(unpinned.$1, pinnedHistoryIds)) {
        filteredUnifiedItems = unpinned.$2;
      } else {
        filteredUnifiedItems = allFilteredUnifiedItems
            .where((item) => !pinnedHistoryIds.contains(item.id))
            .toList(growable: false);
        loaded.unpinned = (pinnedHistoryIds, filteredUnifiedItems);
      }
    }

    // Completion-bridge tracks are hidden from filteredUnifiedItems, so weave
    // them into the front of the swipe-navigation list (matching their pinned
    // lead-zone position); otherwise a just-downloaded track opens with no
    // swipe navigation at all until its row lands in the library query.
    final bridgeNavigationIndexById = <String, int>{};
    final bridgeHistoryItems = <DownloadHistoryItem>[];
    for (final id in bridgeIds) {
      final historyItem = bridgeHistoryById[id];
      if (historyItem == null) continue;
      bridgeNavigationIndexById[id] = bridgeHistoryItems.length;
      bridgeHistoryItems.add(historyItem);
    }
    final (
      downloaded: downloadedNavigationItems,
      downloadedIndexById: downloadedNavigationIndexByUnifiedId,
      local: localNavigationItems,
      localIndexById: localNavigationIndexByUnifiedId,
    ) = _libraryNavigation(
      filterMode,
      filteredUnifiedItems,
      bridgeHistoryItems,
    );

    final leadCount = activeDownloadIds.length + bridgeIds.length;
    // The tab-root Library keeps Songs to songs: collections live on the
    // Playlists page. Section pages opened from Mornye keep them inline.
    final rootLibrary = widget.librarySection == null;
    // A Mornye computer's Songs table is songs alone as well: its
    // collections lead All Playlists.
    final desktopSections =
        context.isMornye && isDesktopPlatform && !rootLibrary;
    final collectionEntries =
        filterMode == 'all' && !rootLibrary && !desktopSections
        ? [
            ..._specialCollectionEntries(collectionState),
            for (var i = 0; i < collectionState.playlistCount; i++)
              _CollectionEntry.playlist(i),
          ]
        : const <_CollectionEntry>[];
    final collectionCount = collectionEntries.length;
    final specialEntries =
        filterMode == 'playlists' && (rootLibrary || desktopSections)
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
        ),
      );
    }

    Widget leadGridCell(int index) {
      if (index < activeDownloadIds.length) {
        final id = activeDownloadIds[index];
        return _QueueItemSliverRow(
          key: ValueKey('dlgrid_$id'),
          itemId: id,
          colorScheme: colorScheme,
          itemBuilder: _buildDownloadGridItem,
        );
      }
      final bridgeId = bridgeIds[index - activeDownloadIds.length];
      return KeyedSubtree(
        key: ValueKey('dlgrid_bridge_$bridgeId'),
        child: _buildBridgeItem(
          context,
          _completionBridge[bridgeId]!,
          colorScheme,
          bridgeHistoryById[bridgeId],
          grid: true,
          navigationItems: downloadedNavigationItems,
          navigationIndex: bridgeNavigationIndexById[bridgeId],
        ),
      );
    }

    // Active downloads and the library tracks below them form one connected
    // run of rows.
    Widget leadListCell(int index) {
      // Sectioned lists and desktop tables keep the active downloads as
      // their own run.
      final runLength = isDesktopPlatform || (rootLibrary && !context.isMornye)
          ? leadCount
          : leadCount + filteredUnifiedItems.length;
      if (index < activeDownloadIds.length) {
        final id = activeDownloadIds[index];
        return TrackCardSegment.at(
          key: ValueKey('dllist_$id'),
          index: index,
          count: runLength,
          child: _QueueItemSliverRow(
            itemId: id,
            colorScheme: colorScheme,
            itemBuilder: _buildQueueItem,
          ),
        );
      }
      final bridgeId = bridgeIds[index - activeDownloadIds.length];
      return TrackCardSegment.at(
        key: ValueKey('dllist_bridge_$bridgeId'),
        index: index,
        count: runLength,
        child: _buildBridgeItem(
          context,
          _completionBridge[bridgeId]!,
          colorScheme,
          bridgeHistoryById[bridgeId],
          grid: false,
          navigationItems: downloadedNavigationItems,
          navigationIndex: bridgeNavigationIndexById[bridgeId],
        ),
      );
    }

    // Songs drag onto playlists; singles do not.
    final playlistDrag = filterMode == 'all';
    // A slide keeps up with songs that load while it scrolls.
    if (_slideSelect.isActive &&
        _slideSelectFilter == filterMode &&
        !identical(_slideSelectItems, filteredUnifiedItems)) {
      _slideSelectItems = filteredUnifiedItems;
      _slideSelectItemIds = [for (final item in filteredUnifiedItems) item.id];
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

    late final songsById = {
      for (final item in filteredUnifiedItems) item.id: item,
    };

    Widget trackTile(UnifiedLibraryItem item, {required bool grid}) {
      // The first hold, and a hold on a selected song, drags to a playlist;
      // any other hold selects and follows the finger over more songs. On a
      // computer the mouse drags without a hold, and a hold only selects.
      final dragsToPlaylist =
          playlistDrag &&
          !isDesktopPlatform &&
          (!_isSelectionMode || _selectedIds.contains(item.id));
      final tile = (grid ? _buildUnifiedGridItem : _buildUnifiedLibraryItem)(
        context,
        item,
        colorScheme,
        downloadedNavigationItems: downloadedNavigationItems,
        downloadedNavigationIndex:
            downloadedNavigationIndexByUnifiedId[item.id],
        localNavigationItems: localNavigationItems,
        localNavigationIndex: localNavigationIndexByUnifiedId[item.id],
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
                  songs: songsById,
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
                feedbackBuilder: (_) => _buildDragFeedback(item),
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

    // A wide page leads its row of tools with the Albums | Singles pills,
    // or gives them a row of their own while no tools show.
    final albumsCountRow =
        filterMode == 'albums' &&
        (filteredGroupedAlbums.isNotEmpty ||
            filteredGroupedLocalAlbums.isNotEmpty);
    final albumsFilterRow =
        filterMode == 'albums' &&
        !albumsCountRow &&
        (_activeFilterCount > 0 ||
            ref.read(downloadHistoryProvider).totalCount > 0 ||
            (ref.read(settingsProvider).localLibraryEnabled &&
                ref.read(localLibraryProvider).totalCount > 0));
    final tracksFilterRow =
        (filterMode == 'all' || filterMode == 'singles') &&
        !songsTable &&
        totalTrackCount == 0 &&
        !showFilteringIndicator &&
        (_activeFilterCount > 0 || unifiedItems.isNotEmpty);
    final modeInRow =
        rootLibrary &&
        materialWideLayout(context) &&
        (albumsCountRow ||
            albumsFilterRow ||
            filterMode == 'singles' &&
                (tracksFilterRow || totalTrackCount > 0 && !songsTable));
    final modeLeading = modeInRow ? _albumsModeToggle(context) : null;

    Widget trackCountHeader({Widget? leading}) => SliverToBoxAdapter(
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
        leading: leading,
        toolsShown: toolsUp,
      ),
    );

    // A thumb sweep can jump an entire viewport every frame. Build only
    // visible grid cells while held, then resume prefetching on release.
    // Keep the same slivers so neither change rebuilds a visible card.
    Widget scrollView({required List<Widget> slivers}) {
      return Builder(
        builder: (context) => CustomScrollView(
          scrollCacheExtent:
              historyViewMode == 'grid' &&
                  LibraryFastScroller.draggingOf(context)
              ? const ScrollCacheExtent.pixels(0)
              : null,
          slivers: slivers,
        ),
      );
    }

    final content = scrollView(
      slivers: [
        if (rootLibrary &&
            (filterMode == 'albums' || filterMode == 'singles') &&
            !modeInRow)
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

        if (totalTrackCount > 0 &&
            showShuffle &&
            context.isMornye &&
            !songsTable)
          SliverToBoxAdapter(
            child: _buildLibraryShuffleButton(context, onPressed: shuffleSongs),
          ),

        if (totalTrackCount > 0 && filterMode == 'all' && !songsTable)
          trackCountHeader(),

        if (albumsCountRow)
          SliverToBoxAdapter(
            child: _countHeaderRow(
              context,
              context.l10n.queueAlbumCount(totalAlbumCount),
              [
                if (rootLibrary)
                  ..._buildLibraryTools(context)
                else
                  _buildFilterButton(context),
              ],
              leading: modeLeading,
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

        if (albumsFilterRow && modeLeading != null)
          SliverToBoxAdapter(
            child: _countHeaderRow(context, null, [
              _buildFilterButton(context),
            ], leading: modeLeading),
          )
        else if (albumsFilterRow)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(edge, 8, edge, 8),
              child: Row(
                children: [const Spacer(), _buildFilterButton(context)],
              ),
            ),
          ),

        if (tracksFilterRow && modeLeading != null)
          SliverToBoxAdapter(
            child: _countHeaderRow(context, null, [
              if (!_isSelectionMode) _buildFilterButton(context),
            ], leading: modeLeading),
          )
        else if (tracksFilterRow)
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

        if (showFilteringIndicator)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(edge, 12, edge, 8),
              child: Row(
                children: [
                  AppLoadingIndicator(
                    size: 18,
                    strokeWidth: 2,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    context.l10n.queueFilteringIndicator,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),

        if (filterMode == 'all' && hasQueueItems)
          _buildQueueHeaderSliver(context, colorScheme),

        if (filterMode == 'albums' &&
            (filteredGroupedAlbums.isNotEmpty ||
                filteredGroupedLocalAlbums.isNotEmpty))
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: edge),
            sliver: AnimatedLibrarySliverGrid(
              maxCrossAxisExtent: _QueueTabState._libraryGridDefaultExtent,
              extentListenable: _libraryGridExtent,
              onWheelZoom: _libraryGridWheel(context),
              extentScale: 1.45,
              minExtent: 150,
              maxExtent: 300,
              // A phone's square covers leave the air between rows to the
              // spacing.
              mainAxisSpacing: _touchLibrary(context) ? 20 : 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.72,
              captionExtent:
                  _phoneGridCaption(context) ??
                  _computerGridCaption(
                    context,
                    8,
                    Theme.of(context).textTheme.bodyMedium,
                    Theme.of(context).textTheme.bodySmall,
                  ),
              delegate: SliverChildBuilderDelegate((context, index) {
                return switch (orderedAlbums[index]) {
                  final _GroupedAlbum album => KeyedSubtree(
                    key: ValueKey(album.key),
                    child: _buildAlbumGridItem(context, album, colorScheme),
                  ),
                  final _GroupedLocalAlbum album => KeyedSubtree(
                    key: ValueKey('local_${album.key}'),
                    child: _buildLocalAlbumGridItem(
                      context,
                      album,
                      colorScheme,
                    ),
                  ),
                };
              }, childCount: orderedAlbums.length),
            ),
          ),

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
              mainAxisSpacing: _touchLibrary(context) ? 20 : 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.72,
              captionExtent:
                  _phoneGridCaption(context) ??
                  _computerGridCaption(
                    context,
                    6,
                    Theme.of(context).textTheme.bodySmall,
                    Theme.of(context).textTheme.labelSmall,
                  ),
              delegate: SliverChildBuilderDelegate(
                playlistGridCell,
                childCount: gridCount,
              ),
            ),
          ),
        ],

        if (filterMode == 'singles') ...[
          if (totalTrackCount > 0 && !songsTable)
            trackCountHeader(leading: modeLeading),
          _buildQueueHeaderSliver(context, colorScheme),
        ],

        // Songs list collections first; singles hide an empty track list.
        if (filterMode == 'all' ||
            (filterMode == 'singles' &&
                (filteredUnifiedItems.isNotEmpty || leadCount > 0)))
          if (historyViewMode == 'grid')
            DesktopGridKeys(
              orderedIds: () => [
                for (final song in filteredUnifiedItems) song.id,
              ],
              selectedIds: _selectedIds,
              onSelect: _applyDesktopClick,
              isCurrent: (id) {
                for (final song in filteredUnifiedItems) {
                  if (song.id != id) continue;
                  final key = _libraryPlaybackKey(song);
                  return ref.read(mediaItemPlaybackUiProvider(key)).isCurrent;
                }
                return false;
              },
              sliver: SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: edge),
                sliver: AnimatedLibrarySliverGrid(
                  maxCrossAxisExtent: _QueueTabState._libraryGridDefaultExtent,
                  extentListenable: _libraryGridExtent,
                  onWheelZoom: _libraryGridWheel(context),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 0.66,
                  captionExtent: _computerGridCaption(
                    context,
                    context.tokens.gapXs + 2,
                    Theme.of(context).textTheme.bodySmall,
                    Theme.of(context).textTheme.labelSmall,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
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
                        return leadGridCell(afterCollections);
                      }
                      final trackIndex = afterCollections - leadCount;
                      if (trackIndex < filteredUnifiedItems.length) {
                        final item = filteredUnifiedItems[trackIndex];
                        return KeyedSubtree(
                          key: ValueKey(item.id),
                          child: DesktopGridCell(
                            id: item.id,
                            child: trackTile(item, grid: true),
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                    childCount:
                        leadCount +
                        collectionCount +
                        filteredUnifiedItems.length,
                  ),
                ),
              ),
            )
          else if (isDesktopPlatform &&
              (filteredUnifiedItems.isNotEmpty ||
                  leadCount > 0 ||
                  collectionCount > 0))
            // Desktop lists songs in the sortable table, with the collections
            // and active downloads leading it.
            _buildLibrarySongTable(
              context,
              filterMode: filterMode,
              items: filteredUnifiedItems,
              leadCount: collectionCount + leadCount,
              leadBuilder: (index) => index < collectionCount
                  ? _buildAllTabListCollectionItem(
                      context: context,
                      colorScheme: colorScheme,
                      entry: collectionEntries[index],
                      collectionState: collectionState,
                      filteredUnifiedItems: filteredUnifiedItems,
                    )
                  : leadListCell(index - collectionCount),
              openAction: (item) => _libraryItemOpenAction(
                item,
                downloadedNavigationItems: downloadedNavigationItems,
                downloadedNavigationIndex:
                    downloadedNavigationIndexByUnifiedId[item.id],
                localNavigationItems: localNavigationItems,
                localNavigationIndex: localNavigationIndexByUnifiedId[item.id],
              ),
            )
          else if (sectioned)
            _buildSectionedTrackSlivers(
              context: context,
              items: filteredUnifiedItems,
              rowLayout: songLayout(),
              leadCount: leadCount,
              leadBuilder: leadListCell,
              rowBuilder: listTile,
            )
          else
            SliverPadding(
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
                      return leadListCell(afterCollections);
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
            ),

        if (!hasQueueItems &&
            totalTrackCount == 0 &&
            (filterMode != 'albums' ||
                (filteredGroupedAlbums.isEmpty &&
                    filteredGroupedLocalAlbums.isEmpty)) &&
            (filterMode != 'playlists' || gridCount == 0) &&
            !showFilteringIndicator &&
            !isPageLoading)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _buildEmptyState(context, colorScheme, filterMode),
          )
        // A spinner would break the stripes; more rows simply follow.
        else if (isPageLoading && !stripedTable)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(edge, 12, edge, 8),
              child: Center(
                child: AppLoadingIndicator(
                  size: 22,
                  strokeWidth: 2,
                  color: colorScheme.primary,
                ),
              ),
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
              (filterMode == 'albums' &&
                  (filteredGroupedAlbums.isNotEmpty ||
                      filteredGroupedLocalAlbums.isNotEmpty)) ||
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
        hasMoreLibrary: hasMoreLibrary,
        isPageLoading: isPageLoading,
      ),
      child: _libraryPageScroller(labelAt: labelAt, child: content),
    );

    if (historyViewMode != 'grid') return scrollAwareContent;
    return TwoFingerPinchListener(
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
              onPressed: () =>
                  pushPage<void>(context, (_) => const LibrarySettingsPage()),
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
                onPressed: () =>
                    pushPage<void>(context, (_) => const LibrarySettingsPage()),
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
  ) {
    return ValueListenableBuilder<int>(
      valueListenable: _embeddedCoverListenable(album.sampleFilePath),
      builder: (context, _, child) {
        final embeddedCoverPath = _resolveDownloadedEmbeddedCoverPath(
          album.sampleFilePath,
        );
        return _buildAlbumGridItemCore(
          context: context,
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
                  cacheWidth: 300,
                  cacheHeight: 300,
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
                  memCacheWidth: 300,
                  memCacheHeight: 300,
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
  ) {
    return LocalLibraryArtworkBuilder(
      coverPath: album.coverPath,
      filePath: album.sampleFilePath,
      builder: (context, coverPath) => _buildAlbumGridItemCore(
        context: context,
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
                cacheWidth: 300,
                cacheHeight: 300,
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
            title: albumName,
            subtitle: artistName,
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
                    onSelected: onPlay,
                  ),
                if (pin != null) homePinMenuAction(context, ref, pin),
              ],
              albumGapMenuActions(context, ref, gap),
            ],
          );
        },
        child: TvTapTarget(
          // A phone's or tablet's cell takes the tap in its own ink.
          onTap: _touchLibrary(context) ? null : onTap,
          child: _touchLibrary(context)
              ? _phoneAlbumCell(
                  context,
                  albumName: albumName,
                  artistName: artistName,
                  coverUrl: coverUrl,
                  completeness: completeness,
                  cover: coverWidget ?? _albumPlaceholder(colorScheme),
                  onTap: onTap,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _AlbumCoverSlot(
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

  /// An album cell on a Material phone: a square cover with no overlay, the
  /// title and the artist under it. An album checked for missing songs adds
  /// its count after the artist.
  Widget _phoneAlbumCell(
    BuildContext context, {
    required String albumName,
    required String artistName,
    required String? coverUrl,
    required AlbumCompleteness? completeness,
    required Widget cover,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final supporting = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // It gives under a press, as Home's shelf tiles do, and its page grows
    // out of it.
    return MornyeZoomSource(
      radius: materialTileCoverRadius,
      child: ExpressivePressable.builder(
        // Once the page grows out of the tile, do not press it in again.
        tapBounce:
            !materialPhoneLayout(context) ||
            theme.platform != TargetPlatform.android,
        builder: (context, pressed) => ShelfTileInk(
          onTap: onTap,
          onHighlightChanged: pressed,
          borderRadius: BorderRadius.circular(materialTileCoverRadius),
          child: _phoneAlbumCaption(
            theme,
            supporting,
            albumName: albumName,
            artistName: artistName,
            coverUrl: coverUrl,
            completeness: completeness,
            cover: cover,
          ),
        ),
      ),
    );
  }

  Widget _phoneAlbumCaption(
    ThemeData theme,
    TextStyle? supporting, {
    required String albumName,
    required String artistName,
    required String? coverUrl,
    required AlbumCompleteness? completeness,
    required Widget cover,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(materialTileCoverRadius),
            // The tile is there at once; its cover fades in over it.
            child: ColoredBox(
              color: theme.colorScheme.surfaceContainerHighest,
              child: SizedBox.expand(child: cover),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          albumName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        Row(
          children: [
            Flexible(
              child: ClickableArtistName(
                artistName: artistName,
                coverUrl: coverUrl,
                style: supporting,
              ),
            ),
            if (completeness != null)
              Text(' · ${completeness.badge}', style: supporting),
          ],
        ),
      ],
    );
  }

  _LoadedSongs _loadedSongs(String filterMode, List<UnifiedLibraryItem> items) {
    final cached = _loadedSongsByMode[filterMode];
    if (cached != null && identical(cached.items, items)) return cached;
    return _loadedSongsByMode[filterMode] = _LoadedSongs(items);
  }

  /// The swipe-navigation lists over [items], [bridgeHistoryItems] first,
  /// kept while the songs and the pinned downloads stay the same.
  _LibraryNavigation _libraryNavigation(
    String filterMode,
    List<UnifiedLibraryItem> items,
    List<DownloadHistoryItem> bridgeHistoryItems,
  ) {
    final cached = _navigationByMode[filterMode];
    if (cached != null &&
        identical(cached.$1, items) &&
        listEquals(cached.$2, bridgeHistoryItems)) {
      return cached.$3;
    }
    final downloaded = <DownloadHistoryItem>[...bridgeHistoryItems];
    final downloadedIndexById = <String, int>{};
    final local = <LocalLibraryItem>[];
    final localIndexById = <String, int>{};
    for (final item in items) {
      final historyItem = item.historyItem;
      if (historyItem != null) {
        downloadedIndexById[item.id] = downloaded.length;
        downloaded.add(historyItem);
      }

      final localItem = item.localItem;
      if (localItem != null) {
        localIndexById[item.id] = local.length;
        local.add(localItem);
      }
    }
    final navigation = (
      downloaded: downloaded,
      downloadedIndexById: downloadedIndexById,
      local: local,
      localIndexById: localIndexById,
    );
    _navigationByMode[filterMode] = (items, bridgeHistoryItems, navigation);
    return navigation;
  }

  List<UnifiedLibraryItem> _selectedItemsFromAll(
    List<UnifiedLibraryItem> allItems,
  ) {
    Map<String, UnifiedLibraryItem>? itemsById;
    for (final loaded in _loadedSongsByMode.values) {
      if (identical(loaded.items, allItems)) {
        itemsById = loaded.byId;
        break;
      }
    }
    itemsById ??= {for (final item in allItems) item.id: item};
    return _selectedIds
        .map((id) => itemsById![id])
        .whereType<UnifiedLibraryItem>()
        .toList(growable: false);
  }
}

/// A pointer album cell's cover: square over its caption on a Material
/// computer, the room over the caption elsewhere.
class _AlbumCoverSlot extends StatelessWidget {
  const _AlbumCoverSlot({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => _computerLibrary(context)
      ? AspectRatio(aspectRatio: 1, child: child)
      : Expanded(child: child);
}

/// What a Library page derives from one list of loaded songs.
class _LoadedSongs {
  _LoadedSongs(this.items);

  final List<UnifiedLibraryItem> items;
  late final Map<String, UnifiedLibraryItem> byId = {
    for (final item in items) item.id: item,
  };
  late final Set<String> ids = byId.keys.toSet();

  /// The songs without the pinned download rows, by the pinned row ids.
  (Set<String>, List<UnifiedLibraryItem>)? unpinned;
}

/// Swipe-navigation lists over a Library page's songs, with each song's
/// position in them.
typedef _LibraryNavigation = ({
  List<DownloadHistoryItem> downloaded,
  Map<String, int> downloadedIndexById,
  List<LocalLibraryItem> local,
  Map<String, int> localIndexById,
});
