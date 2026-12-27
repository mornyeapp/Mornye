part of 'queue_tab.dart';

extension _QueueTabNavigation on _QueueTabState {
  Future<void> _openFile(
    String filePath, {
    String title = '',
    String artist = '',
    String album = '',
    String coverUrl = '',
  }) async {
    final cleanPath = _cleanFilePath(filePath);
    try {
      final fallbackTitle = cleanPath.split('/').last.split('\\').last;
      await ref
          .read(playbackProvider.notifier)
          .playLocalPath(
            path: cleanPath,
            title: title.isNotEmpty ? title : fallbackTitle,
            artist: artist,
            album: album,
            coverUrl: coverUrl,
          );
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  /// The Library list [filterMode] shows, in [sortMode] and the active
  /// filters, without the search text: the list a song played while
  /// searching continues into.
  LibrarySongListRequest _songListFor(String filterMode, String sortMode) => (
    filterMode: filterMode,
    sortMode: sortMode,
    source: _filterSource,
    quality: _filterQuality,
    format: _filterFormat,
    metadata: _filterMetadata,
    includeLocal: ref.read(settingsProvider).localLibraryEnabled,
  );

  /// The Songs list a song played from the Library search continues into,
  /// in the order the Songs page shows.
  LibrarySongListRequest _searchSongList() =>
      _songListFor('all', ref.read(settingsProvider).historySortMode);

  /// Plays [item] and queues the rest of the merged library (downloaded + local
  /// in display order) so playback continues to the next track. Honors player
  /// mode and shuffle. While a search narrows the list, the song plays on
  /// into the whole list around it, as the same tap without the search does.
  Future<void> _playLibraryItem(
    UnifiedLibraryItem item,
    List<UnifiedLibraryItem> libraryItems,
  ) async {
    try {
      final player = ref.read(playbackProvider.notifier);
      if (_searchQuery.isNotEmpty) {
        final mode =
            widget.librarySection ??
            ref.read(settingsProvider).historyFilterMode;
        await player.playLibrarySong(
          item,
          list: _songListFor(mode == 'singles' ? 'singles' : 'all', _sortMode),
          fallback: libraryItems,
        );
        return;
      }
      final playable = _playableSongs(libraryItems);
      if (playable.isEmpty) return;
      final start = playable.indexWhere((u) => u.id == item.id);
      await player.playMappedQueue(
        playable,
        playableFromLibrary,
        startIndex: start < 0 ? 0 : start,
        externalPath: item.filePath,
      );
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  /// Plays the songs the Songs page lists, in its sort and filters, from a
  /// random one with shuffle on, as folder and album pages do. A list the
  /// page has not [complete]ly loaded is read whole first; an external
  /// player opens one file and needs no list.
  Future<void> _shuffleLibrarySongs(
    List<UnifiedLibraryItem> loaded, {
    required bool complete,
  }) async {
    List<LibraryPlaybackSong>? songs;
    if (!complete &&
        _searchQuery.isEmpty &&
        ref.read(settingsProvider).playerMode == 'internal') {
      // A list that cannot be read leaves the loaded songs to play.
      songs = await readLibrarySongList(
        ProviderScope.containerOf(context, listen: false),
        _songListFor('all', _sortMode),
      ).catchError((Object _) => null);
      if (!mounted) return;
    }
    Future<void> shuffle<T>(
      List<T> items,
      PlayableMedia Function(T) convert,
    ) async {
      if (items.isEmpty) return;
      final start = Random().nextInt(items.length);
      await ref.read(musicPlayerControllerProvider).setShuffle(true);
      if (!mounted) return;
      await ref
          .read(playbackProvider.notifier)
          .playMappedQueue(items, convert, startIndex: start);
    }

    try {
      if (songs == null) {
        await shuffle(_playableSongs(loaded), playableFromLibrary);
      } else {
        await shuffle(songs, (song) => song.media);
      }
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  /// A song with a file; a CUE track only in the built-in player, as another
  /// app would play the sheet's whole audio file.
  List<UnifiedLibraryItem> _playableSongs(List<UnifiedLibraryItem> songs) {
    final internal = ref.read(settingsProvider).playerMode == 'internal';
    return [
      for (final song in songs)
        if (song.filePath.trim().isNotEmpty &&
            (internal || !isCueVirtualPath(song.filePath)))
          song,
    ];
  }

  Future<void> _navigateToMetadataScreen(DownloadItem item) async {
    final historyItem = ref
        .read(downloadHistoryProvider)
        .items
        .firstWhere(
          (h) => h.filePath == item.filePath,
          orElse: () => DownloadHistoryItem(
            id: item.id,
            trackName: item.track.name,
            artistName: item.track.artistName,
            albumName: item.track.albumName,
            coverUrl: item.track.coverUrl,
            filePath: item.filePath ?? '',
            downloadedAt: DateTime.now(),
            service: item.service,
          ),
        );

    await _navigateToHistoryMetadataScreen(historyItem, libraryRow: false);
  }

  Future<void> _navigateToHistoryMetadataScreen(
    DownloadHistoryItem item, {
    List<DownloadHistoryItem>? navigationItems,
    int? navigationIndex,
    bool libraryRow = true,
  }) async {
    _searchFocusNode.unfocus();
    final query = _searchController.text;
    await openDownloadedTrackDetails(
      context,
      item,
      navigationItems: navigationItems,
      navigationIndex: navigationIndex,
      coverHeroTag: libraryRow ? 'cover_lib_dl_${item.id}' : null,
      onCoverChanged: _embeddedCoverChangedCallback(item.filePath),
      canOpen: () =>
          !_searchFocusNode.hasFocus && _searchController.text == query,
    );
  }

  Future<void> _navigateToLocalMetadataScreen(
    LocalLibraryItem item, {
    List<LocalLibraryItem>? navigationItems,
    int? navigationIndex,
  }) async {
    _searchFocusNode.unfocus();
    final query = _searchController.text;
    await prepareTrackDetailsCover(
      context,
      item.filePath,
      fallback: item.coverPath,
    );
    if (!mounted ||
        !(widget.tabActive?.value ?? true) ||
        _searchFocusNode.hasFocus ||
        _searchController.text != query) {
      return;
    }
    await Navigator.push(
      context,
      slidePageRoute<void>(
        page: TrackMetadataScreen(
          localItem: item,
          localNavigationItems: navigationItems,
          navigationIndex: navigationIndex,
          coverHeroTag: 'cover_lib_local_${item.id}',
        ),
      ),
    );
  }

  void _navigateWithUnfocus(Route<dynamic> route) {
    _searchFocusNode.unfocus();
    Navigator.of(context).push(route).then((_) => _searchFocusNode.unfocus());
  }

  /// Opens [page] out of the cell just tapped, when one was.
  void _openFromCell(Widget page) => _navigateWithUnfocus(
    cardPageRoute<void>(
      Navigator.of(context),
      (_) => page,
      card: takeTappedCard(),
    ),
  );

  void _navigateToDownloadedAlbum(_GroupedAlbum album) {
    _openFromCell(
      album.mixedAlbumKey != null
          ? LibraryMixScreen.album(
              album: LibraryBrowseEntry(
                source: 'mixed',
                key: album.mixedAlbumKey!,
                name: album.albumName,
                artist: album.artistName,
                cover: album.coverUrl,
                samplePath: album.sampleFilePath,
                trackCount: album.displayTrackCount,
              ),
            )
          : DownloadedAlbumScreen(
              albumName: album.albumName,
              artistName: album.artistName,
              coverUrl: album.coverUrl,
              sampleFile: album.sampleFilePath,
            ),
    );
  }

  /// Plays a scanned album from its first track, loading its tracks when the
  /// Library page did not.
  Future<void> _playLocalAlbum(_GroupedLocalAlbum album) async {
    try {
      await playLocalAlbum(
        ref,
        album.tracks.isNotEmpty
            ? album.tracks
            : await _loadLocalAlbumTracks(album),
      );
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  Future<void> _playDownloadedAlbum(_GroupedAlbum album) async {
    try {
      if (album.mixedAlbumKey case final key?) {
        await playMixedAlbum(ref, key);
        return;
      }
      await playDownloadedAlbum(
        ref,
        albumName: album.albumName,
        artistName: album.artistName,
      );
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  void _navigateToLocalAlbum(_GroupedLocalAlbum album) {
    Future<List<LocalLibraryItem>> loadTracks() => _loadLocalAlbumTracks(album);

    _openFromCell(
      LocalAlbumScreen(
        albumName: album.albumName,
        artistName: album.artistName,
        coverPath: album.coverPath,
        tracks: album.tracks,
        loadTracks: album.tracks.isEmpty && album.displayTrackCount > 0
            ? loadTracks
            : null,
      ),
    );
  }

  Future<List<LocalLibraryItem>> _loadLocalAlbumTracks(
    _GroupedLocalAlbum album,
  ) async {
    var rows = album.albumKey.isNotEmpty
        ? await LibraryDatabase.instance.getQueueLocalAlbumTracksByKey(
            album.albumKey,
          )
        : await LibraryDatabase.instance.getQueueLocalAlbumTracks(
            album.albumName,
            album.artistName,
          );
    if (rows.isEmpty && album.albumKey.isNotEmpty) {
      rows = await LibraryDatabase.instance.getQueueLocalAlbumTracks(
        album.albumName,
        album.artistName,
      );
    }
    return rows.map(LocalLibraryItem.fromJson).toList(growable: false);
  }

  void _openWishlistFolder() {
    _openFromCell(
      const LibraryTracksFolderScreen(mode: LibraryTracksFolderMode.wishlist),
    );
  }

  void _openLovedFolder() {
    _openFromCell(
      const LibraryTracksFolderScreen(mode: LibraryTracksFolderMode.loved),
    );
  }

  void _openFavoriteArtistsFolder() {
    _openFromCell(const FavoriteArtistsScreen());
  }

  void _openPlaylistById(String playlistId) {
    _openFromCell(
      LibraryTracksFolderScreen(
        mode: LibraryTracksFolderMode.playlist,
        playlistId: playlistId,
      ),
    );
  }

  Future<void> _showCreatePlaylistDialog(BuildContext context) =>
      showCreatePlaylistSheet(context, ref);

  /// Pass a finite [size] (e.g. 56) for list view, or `null` for grid view
  /// where the widget should expand to fill its parent.
  Widget _buildPlaylistCover(
    BuildContext context,
    UserPlaylistCollection playlist,
    ColorScheme colorScheme, [
    double? size,
  ]) {
    final borderRadius = BorderRadius.circular(8);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheExtent = size != null
        ? (size * dpr).round().clamp(64, 1024)
        : 420;
    final placeholder = materialRefreshedLayout(context)
        ? _quietCollectionTile(
            context,
            Icons.queue_music,
            colorScheme.onSurfaceVariant,
            size,
          )
        : _playlistIconFallback(colorScheme, size);

    final customCoverPath = playlist.coverImagePath;

    // Offline, a web cover not cached shows the art of a song file instead.
    Future<String?> findSongFile() async => firstTrackSongFile(
      playlist.tracks.isNotEmpty
          ? [for (final entry in playlist.tracks.take(16)) entry.track]
          : await LibraryCollectionsDatabase.instance
                .playlistTrackPages(playlist.id, firstPage: 16)
                .first,
      library: LibraryDatabase.instance,
      history: HistoryDatabase.instance,
    );

    Widget image(String? cover) => LocalOrNetworkCoverImage(
      key: ValueKey(playlist.id),
      url: cover ?? '',
      width: size,
      height: size,
      borderRadius: borderRadius,
      localCacheWidth: cacheExtent,
      networkCacheWidth: cacheExtent,
      placeholder: (_) => placeholder,
      findSongFile:
          (customCoverPath == null || customCoverPath.isEmpty) &&
              playlist.trackCount > 0
          ? findSongFile
          : null,
    );

    // The first song's stored cover can name a file this device does not
    // have, such as a playlist another device made: the Library answers.
    return Consumer(
      builder: (context, ref, _) => image(watchPlaylistCover(ref, playlist)),
    );
  }

  /// When [size] is null the container expands to fill its parent (grid view)
  /// and uses a fixed icon size.
  Widget _playlistIconFallback(ColorScheme colorScheme, [double? size]) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: AppIcon(
        Icons.queue_music,
        color: colorScheme.onSecondaryContainer,
        size: size != null ? size * 0.5 : 40,
      ),
    );
  }

  /// When selection mode is active and the dragged item is among the selected,
  /// all selected tracks are added to the playlist.
  Future<void> _onTrackDroppedOnPlaylist(
    BuildContext context,
    UnifiedLibraryItem item,
    String playlistId,
    String playlistName, {
    List<UnifiedLibraryItem> allItems = const [],
  }) async {
    final notifier = ref.read(libraryCollectionsProvider.notifier);

    if (_isSelectionMode &&
        _selectedIds.isNotEmpty &&
        _selectedIds.contains(item.id)) {
      final selectedItems = allItems
          .where((e) => _selectedIds.contains(e.id))
          .toList();
      if (selectedItems.isEmpty) {
        selectedItems.add(item);
      }

      final batchResult = await notifier.addTracksToPlaylist(
        playlistId,
        selectedItems.map((selected) => selected.toTrack()),
      );
      final addedCount = batchResult.addedCount;
      final alreadyCount = batchResult.alreadyInPlaylistCount;

      if (!context.mounted) return;
      final message = addedCount > 0
          ? alreadyCount > 0
                ? context.l10n.collectionAddedTracksToPlaylistWithExisting(
                    addedCount,
                    playlistName,
                    alreadyCount,
                  )
                : context.l10n.collectionAddedTracksToPlaylist(
                    addedCount,
                    playlistName,
                  )
          : context.l10n.collectionAlreadyInPlaylist(playlistName);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      _exitSelectionMode();
      return;
    }

    final track = item.toTrack();
    final added = await notifier.addTrackToPlaylist(playlistId, track);

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added
              ? context.l10n.collectionAddedToPlaylist(playlistName)
              : context.l10n.collectionAlreadyInPlaylist(playlistName),
        ),
      ),
    );
  }

  /// Whether songs in hand find the playlists at the foot of the page.
  bool _playlistShelf(BuildContext context) =>
      materialWideLayout(context) && !isDesktopPlatform;

  List<Track> _tracksInHand(
    UnifiedLibraryItem item,
    List<UnifiedLibraryItem> visibleItems,
  ) {
    final selected = _isSelectionMode && _selectedIds.contains(item.id)
        ? _selectedItemsFromAll(visibleItems)
        : const <UnifiedLibraryItem>[];
    return [
      for (final song in selected.isEmpty ? [item] : selected) song.toTrack(),
    ];
  }

  /// Puts the songs let go on the shelf into [playlist]. Its pocket shows
  /// them; the rest is returned to be said.
  Future<String?> _dropOnShelf(
    UnifiedLibraryItem item,
    UserPlaylistCollection playlist,
    List<UnifiedLibraryItem> visibleItems,
  ) async {
    final l10n = context.l10n;
    final tracks = _tracksInHand(item, visibleItems);
    _exitSelectionMode();
    try {
      final result = await ref
          .read(libraryCollectionsProvider.notifier)
          .addTracksToPlaylist(playlist.id, tracks);
      final existing = result.alreadyInPlaylistCount;
      return existing == 0
          ? null
          : result.addedCount == 0
          ? l10n.collectionAlreadyInPlaylist(playlist.name)
          : l10n.collectionAddedTracksToPlaylistWithExisting(
              result.addedCount,
              playlist.name,
              existing,
            );
    } catch (error, stack) {
      AppLogger(
        'Library',
      ).e('Failed to add songs from the shelf', error, stack);
      return l10n.errorMessage(error);
    }
  }

  void _dropOnNewPlaylist(
    UnifiedLibraryItem item,
    List<UnifiedLibraryItem> visibleItems,
  ) {
    final tracks = _tracksInHand(item, visibleItems);
    _exitSelectionMode();
    unawaited(
      showAddTracksToPlaylistSheet(context, ref, tracks, toNewPlaylist: true),
    );
  }

  WidgetBuilder _buildDragFeedback(UnifiedLibraryItem item) => (context) {
    final isDraggingMultiple =
        _isSelectionMode &&
        _selectedIds.contains(item.id) &&
        _selectedIds.length > 1;
    final song = _playlistShelf(context) ? item.toTrack() : null;
    return ValueListenableBuilder(
      valueListenable: SongsInHand.named,
      builder: (context, named, _) => LibraryPlaylistDragChip(
        trackName: item.trackName,
        count: isDraggingMultiple ? _selectedIds.length : 1,
        song: song,
        folded: named,
      ),
    );
  };
}
