part of 'queue_tab.dart';

extension _QueueTabSelectionActions on _QueueTabState {
  void _selectDraggedTrack(
    UnifiedLibraryItem item,
    List<UnifiedLibraryItem> visibleItems,
  ) {
    // Holding an already-selected track drags the existing batch without
    // extending the range back to the selection anchor.
    if (_isSelectionMode && _selectedIds.contains(item.id)) return;
    if (_isSelectionMode) {
      _selectRangeTo(item.id, visibleItems);
    } else {
      _enterSelectionMode(item.id);
    }
  }

  /// A long press on a song of the [filterMode] page: selects it, or the
  /// range up to it from the song selected last, then follows the finger
  /// over more songs.
  void _holdToSelect(
    String filterMode,
    UnifiedLibraryItem item,
    List<UnifiedLibraryItem> visibleItems,
  ) {
    // A slide replaces that range with the songs it passes.
    final before = {..._selectedIds};
    if (_isSelectionMode) {
      _selectRangeTo(item.id, visibleItems);
    } else {
      _enterSelectionMode(item.id);
    }
    _slideSelect.begin(item.id);
    if (!_slideSelect.isActive) return;
    _slideSelectFilter = filterMode;
    _slideSelectItemIds = _songsFor(visibleItems).order;
    _slideSelectBase = before;
  }

  void _applySlideSelection(Object anchor, Object current) {
    final base = _slideSelectBase;
    if (base == null || !mounted) return;
    _setState(() {
      applySlideSelection(
        selected: _selectedIds,
        base: base,
        visibleItems: _slideSelectItemIds,
        anchor: anchor as String,
        target: current as String,
      );
      _selectionAnchorId = current;
    });
  }

  void _startLibraryTrackDrag() {
    _setState(() {
      _isDraggingLibraryTrack = true;
      // Called before the hold selects, so not selecting yet means this
      // drag starts the selection.
      _foldWaitsForDrag = !_isSelectionMode && materialRefreshedLayout(context);
    });
    _hideSelectionOverlay();
  }

  void _endLibraryTrackDrag() {
    if (!mounted) return;
    _carriedSongs.value = null;
    _setState(() {
      _isDraggingLibraryTrack = false;
      _foldWaitsForDrag = false;
    });
  }

  void _enterSelectionMode(String itemId) {
    HapticFeedback.mediumImpact();
    _setState(() {
      _isPlaylistSelectionMode = false;
      _selectedPlaylistIds.clear();
      _isSelectionMode = true;
      _selectedIds.add(itemId);
      _selectionAnchorId = itemId;
    });
    _hidePlaylistSelectionOverlay();
  }

  void _exitSelectionMode() {
    _setState(() {
      _pendingSelectAll = null;
      _isSelectionMode = false;
      _foldWaitsForDrag = false;
      _selectedIds.clear();
      _selectionAnchorId = null;
    });
    _hideSelectionOverlay();
  }

  void _toggleSelection(String itemId) {
    var shouldHideOverlay = false;
    _setState(() {
      _selectionAnchorId = toggleOrderedSelection(
        selected: _selectedIds,
        target: itemId,
      );
      if (_selectedIds.isEmpty && !mornyePicksInChrome(context)) {
        _isSelectionMode = false;
        shouldHideOverlay = true;
      }
    });
    if (shouldHideOverlay) {
      _hideSelectionOverlay();
    }
  }

  /// Takes every mark away. Mornye stays ready to pick until Done.
  void _deselectAll() => mornyePicksInChrome(context)
      ? _setState(() {
          _selectedIds.clear();
          _selectionAnchorId = null;
        })
      : _exitSelectionMode();

  Future<void> _selectAll(List<UnifiedLibraryItem> items) async {
    if (_pendingSelectAll != null) return;
    if (_hasMoreSelectableTracks) {
      final request = Object();
      _setState(() => _pendingSelectAll = request);
      if (!mornyePicksInChrome(context)) _hideSelectionOverlay();
      final settings = ref.read(settingsProvider);
      final mode = widget.librarySection ?? settings.historyFilterMode;
      final refresh = _pageRefresh;
      final initialSelection = {..._selectedIds};
      bool isCurrent() =>
          mounted &&
          !_isPlaylistSelectionMode &&
          identical(request, _pendingSelectAll) &&
          refresh == _pageRefresh &&
          (widget.librarySection ??
                  ref.read(settingsProvider).historyFilterMode) ==
              mode &&
          ref.read(settingsProvider).localLibraryEnabled ==
              settings.localLibraryEnabled &&
          setEquals(initialSelection, _selectedIds);
      try {
        final all = await _pager.loadAllForSelection(
          filterMode: mode,
          requestAt: (offset, previous) => _pageRequestAt(
            mode,
            offset,
            localLibraryEnabled: settings.localLibraryEnabled,
            cursor: previous?.nextCursor,
          ),
          readPage: _readQueueLibraryPage,
          isLastPage: (page) =>
              page.items.length < _QueueTabState._libraryPageSize,
          isCurrent: isCurrent,
        );
        if (all == null || !isCurrent()) return;
        items = all.items;
      } catch (error, stack) {
        if (mounted && isCurrent()) {
          AppLogger('Library').e('Failed to select all tracks', error, stack);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.l10n.libraryLoadFailed)),
          );
        }
        return;
      } finally {
        if (mounted && identical(request, _pendingSelectAll)) {
          _setState(() => _pendingSelectAll = null);
        }
      }
    }
    _setState(() {
      _isPlaylistSelectionMode = false;
      _selectedPlaylistIds.clear();
      _selectedIds
        ..clear()
        ..addAll(items.map((e) => e.id));
      _selectionAnchorId = items.lastOrNull?.id;
      _isSelectionMode = _selectedIds.isNotEmpty;
    });
    _hidePlaylistSelectionOverlay();
    if (!_isSelectionMode) _hideSelectionOverlay();
  }

  /// A desktop click of [kind] on a library song; [orderedIds] lists the
  /// songs in the order shown.
  void _applyDesktopClick(
    String itemId,
    DesktopClick kind,
    List<String> orderedIds,
  ) {
    var shouldHideOverlay = false;
    _setState(() {
      _isPlaylistSelectionMode = false;
      _selectedPlaylistIds.clear();
      _selectionAnchorId = applyDesktopClickTo(
        _selectedIds,
        target: itemId,
        kind: kind,
        orderedIds: orderedIds,
        anchor: _selectionAnchorId,
      );
      _isSelectionMode = _selectedIds.isNotEmpty;
      shouldHideOverlay = !_isSelectionMode;
    });
    _hidePlaylistSelectionOverlay();
    if (shouldHideOverlay) _hideSelectionOverlay();
  }

  /// Opens the desktop menu of a library song. A song outside the selection
  /// becomes the selection for this menu only, so the menu acts on the song
  /// clicked: the selection toolbar does not open under the menu, and the
  /// selection ends if the menu closes without a choice.
  Future<void> _showLibraryItemMenu(
    BuildContext context,
    UnifiedLibraryItem item,
    List<UnifiedLibraryItem> libraryItems,
    Offset position, {
    VoidCallback? onOpenDetails,
  }) async {
    final forMenu = !_selectedIds.contains(item.id);
    if (forMenu) {
      _contextMenuSelection = true;
      _applyDesktopClick(item.id, DesktopClick.replace, const []);
      _hideSelectionOverlay();
    }
    final chosen = await showContextMenu(
      context,
      position: position,
      subject: libraryTrackMenuSubject(
        context,
        _selectedItemsFromAll(libraryItems),
      ),
      groups: libraryTrackMenuGroups(
        context,
        ref,
        items: _selectedItemsFromAll(libraryItems),
        onPlay: () => _playLibraryItem(item, libraryItems),
        onOpenDetails: onOpenDetails,
        onDone: _exitSelectionMode,
        onReEnrich: (task) => _reEnrichSelectedFromQueue(libraryItems, task),
        onConvert: () => _showBatchConvertSheet(this.context, libraryItems),
        onDelete: () => _deleteSelected(libraryItems),
      ),
    );
    if (!forMenu || !mounted) return;
    // A bulk action (re-enrich, convert, delete) kept the selection and
    // shows the toolbar again.
    _setState(() => _contextMenuSelection = false);
    if (!chosen) _exitSelectionMode();
  }

  void _selectRangeTo(String itemId, List<UnifiedLibraryItem> visibleItems) {
    HapticFeedback.selectionClick();
    _setState(() {
      _isSelectionMode = true;
      _selectionAnchorId = addOrderedSelectionRange(
        selected: _selectedIds,
        visibleItems: _songsFor(visibleItems).order,
        target: itemId,
        anchor: _selectionAnchorId,
      );
    });
  }

  void _hideSelectionOverlay() {
    _selectionOverlay.hide();
  }

  void _syncSelectionOverlay({
    required List<UnifiedLibraryItem> items,
    required double bottomPadding,
  }) {
    if (!mounted) return;
    // A sheet rises over Mornye's bar, which is part of the shell.
    if ((_pendingSelectAll != null || _suppressSelectionOverlay) &&
            !mornyePicksInChrome(context) ||
        _contextMenuSelection ||
        _isDraggingLibraryTrack ||
        !_isSelectionMode ||
        _isPlaylistSelectionMode) {
      _hideSelectionOverlay();
      return;
    }

    _selectionOverlayItems = items;
    _selectionOverlayBottomPadding = bottomPadding;
    _selectionOverlay.show(
      context,
      (_) => _buildSelectionBottomBar(
        context,
        Theme.of(context).colorScheme,
        _selectionOverlayItems,
        _selectionOverlayBottomPadding,
      ),
    );
  }

  void _hidePlaylistSelectionOverlay() {
    _playlistSelectionOverlay.hide();
  }

  /// The [playlists] this page shows: Playlists narrows them by the search.
  List<UserPlaylistCollection> _shownPlaylists(
    List<UserPlaylistCollection> playlists,
  ) {
    final mode =
        widget.librarySection ?? ref.read(settingsProvider).historyFilterMode;
    if (mode != 'playlists' || _searchQuery.isEmpty) return playlists;
    return [
      for (final playlist in playlists)
        if (playlist.name.toLowerCase().contains(_searchQuery)) playlist,
    ];
  }

  /// The selected playlists this page shows, the ones the actions reach.
  Set<String> get _shownSelectedPlaylistIds => {
    for (final playlist in _shownPlaylists(
      ref.read(libraryCollectionsProvider).playlists,
    ))
      if (_selectedPlaylistIds.contains(playlist.id)) playlist.id,
  };

  void _syncPlaylistSelectionOverlay({
    required List<UserPlaylistCollection> playlists,
    required double bottomPadding,
  }) {
    if (!mounted) return;
    if (_suppressSelectionOverlay && !mornyePicksInChrome(context) ||
        !_isPlaylistSelectionMode ||
        _isSelectionMode) {
      _hidePlaylistSelectionOverlay();
      return;
    }

    _playlistSelectionOverlayItems = _shownPlaylists(playlists);
    _playlistSelectionOverlayBottomPadding = bottomPadding;
    _playlistSelectionOverlay.show(
      context,
      (_) => _buildPlaylistSelectionBottomBar(
        context,
        Theme.of(context).colorScheme,
        _playlistSelectionOverlayItems,
        _playlistSelectionOverlayBottomPadding,
      ),
    );
  }

  void _enterPlaylistSelectionMode(String playlistId) {
    HapticFeedback.mediumImpact();
    _setState(() {
      _isSelectionMode = false;
      _selectedIds.clear();
      _selectionAnchorId = null;
      _isPlaylistSelectionMode = true;
      _selectedPlaylistIds.add(playlistId);
    });
    _hideSelectionOverlay();
  }

  void _exitPlaylistSelectionMode() {
    _setState(() {
      _isPlaylistSelectionMode = false;
      _selectedPlaylistIds.clear();
    });
    _hidePlaylistSelectionOverlay();
  }

  void _togglePlaylistSelection(String playlistId) {
    var shouldHideOverlay = false;
    _setState(() {
      if (_selectedPlaylistIds.contains(playlistId)) {
        _selectedPlaylistIds.remove(playlistId);
        if (_selectedPlaylistIds.isEmpty && !mornyePicksInChrome(context)) {
          _isPlaylistSelectionMode = false;
          shouldHideOverlay = true;
        }
      } else {
        _selectedPlaylistIds.add(playlistId);
      }
    });
    if (shouldHideOverlay) {
      _hidePlaylistSelectionOverlay();
    }
  }

  void _selectAllPlaylists(List<UserPlaylistCollection> playlists) {
    _setState(() {
      _selectedPlaylistIds.addAll(playlists.map((e) => e.id));
    });
  }

  Future<void> _downloadAllSelectedPlaylists(BuildContext context) async {
    final selectedIds = _shownSelectedPlaylistIds;
    final collectionsState = ref.read(libraryCollectionsProvider);
    final selectedPlaylists = collectionsState.playlists
        .where((p) => selectedIds.contains(p.id))
        .toList();

    final totalTracks = selectedPlaylists.fold<int>(
      0,
      (sum, p) => sum + p.trackCount,
    );

    if (totalTracks == 0) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.snackbarSelectedPlaylistsEmpty),
      );
      return;
    }

    await confirmDownloadAll(
      context,
      ref,
      totalTracks,
      () => _queuePlaylists(context, selectedIds, totalTracks),
      message: context.l10n.dialogDownloadPlaylistsMessage(
        totalTracks,
        selectedPlaylists.length,
      ),
    );
  }

  Future<void> _queuePlaylists(
    BuildContext context,
    Set<String> selectedIds,
    int totalTracks,
  ) async {
    await ref
        .read(libraryCollectionsProvider.notifier)
        .ensurePlaylistsLoaded(selectedIds);
    if (!context.mounted) return;
    final selectedPlaylists = ref
        .read(libraryCollectionsProvider)
        .playlists
        .where((playlist) => selectedIds.contains(playlist.id))
        .toList(growable: false);

    final settings = ref.read(settingsProvider);
    final extensionState = ref.read(extensionProvider);
    final queueNotifier = ref.read(downloadQueueProvider.notifier);

    /// False when no extension can download, which it says itself.
    bool enqueueAll({String? qualityOverride, String? service}) {
      final svc =
          service ??
          resolveEffectiveDownloadService(
            settings.defaultService,
            extensionState,
          );
      if (svc.isEmpty) {
        if (mounted) {
          showAppSnackBar(
            context,
            content: Text(context.l10n.extensionsNoDownloadProvider),
          );
        }
        return false;
      }
      queueNotifier.addBatchesToQueue(
        [
          for (final playlist in selectedPlaylists)
            DownloadQueueBatch(
              tracks: playlist.tracks.map((entry) => entry.track).toList(),
              playlistName: playlist.name,
            ),
        ],
        svc,
        qualityOverride: qualityOverride,
      );
      return true;
    }

    if (settings.askQualityBeforeDownload || settings.allowQualityVariants) {
      DownloadServicePicker.show(
        context,
        trackName: context.l10n.tracksCount(totalTracks),
        artistName: context.l10n.playlistsCount(selectedPlaylists.length),
        // One of each playlist before a second one of the first.
        covers: [
          for (final playlist in selectedPlaylists)
            playlist.tracks.firstOrNull?.track.coverUrl,
          for (final playlist in selectedPlaylists)
            for (final entry in playlist.tracks.take(20)) entry.track.coverUrl,
        ],
        onSelect: (quality, service) {
          if (!enqueueAll(qualityOverride: quality, service: service)) return;
          if (!mounted) return;
          _exitPlaylistSelectionMode();
          showAppSnackBar(
            context,
            content: Text(context.l10n.snackbarAddedTracksToQueue(totalTracks)),
          );
        },
      );
    } else {
      if (!enqueueAll()) return;
      _exitPlaylistSelectionMode();
      showAppSnackBar(
        context,
        content: Text(context.l10n.snackbarAddedTracksToQueue(totalTracks)),
      );
    }
  }

  Future<void> _deleteSelectedPlaylists(BuildContext context) async {
    final selectedIds = _shownSelectedPlaylistIds;
    final count = selectedIds.length;
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.collectionDeletePlaylist,
      message: context.l10n.collectionDeletePlaylistsMessage(count),
      confirmLabel: context.l10n.dialogDelete,
      destructive: true,
      cancelIsDefault: true,
      confirmStyle: FilledButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );

    if (!confirmed || !context.mounted) return;

    final notifier = ref.read(libraryCollectionsProvider.notifier);
    await notifier.deletePlaylists(selectedIds);

    if (!context.mounted) return;
    _exitPlaylistSelectionMode();
    showAppSnackBar(
      context,
      content: Text(context.l10n.collectionPlaylistsDeleted(count)),
    );
  }

  Widget _buildPlaylistSelectionBottomBar(
    BuildContext context,
    ColorScheme colorScheme,
    List<UserPlaylistCollection> playlists,
    double bottomPadding,
  ) {
    final selectedCount = _shownSelectedPlaylistIds.length;
    final allSelected =
        selectedCount == playlists.length && playlists.isNotEmpty;

    return SelectionBottomBar(
      selectedCount: selectedCount,
      allSelected: allSelected,
      onClose: _exitPlaylistSelectionMode,
      onToggleSelectAll: () {
        if (allSelected) {
          mornyePicksInChrome(context)
              ? _setState(_selectedPlaylistIds.clear)
              : _exitPlaylistSelectionMode();
        } else {
          _selectAllPlaylists(playlists);
        }
      },
      bottomPadding: bottomPadding,
      allSelectedLabel: context.l10n.selectionAllPlaylistsSelected,
      tapToSelectLabel: context.l10n.selectionTapPlaylistsToSelect,
      // The refreshed bar lays out plain actions; its title carries the
      // count.
      children: context.isMornye || materialRefreshedLayout(context)
          ? [
              SelectionActionButton(
                id: SelectionActionId.download,
                icon: Icons.download_rounded,
                label: context.l10n.dialogDownload,
                onPressed: selectedCount > 0
                    ? () => _downloadAllSelectedPlaylists(context)
                    : null,
                colorScheme: colorScheme,
              ),
              SelectionActionButton(
                id: SelectionActionId.delete,
                icon: Icons.delete_outline,
                label: context.l10n.dialogDelete,
                onPressed: selectedCount > 0
                    ? () => _deleteSelectedPlaylists(context)
                    : null,
                colorScheme: colorScheme,
                destructive: true,
              ),
            ]
          : [
              SizedBox(
                width: double.infinity,
                child: ExpressiveButton(
                  onPressed: selectedCount > 0
                      ? () => _downloadAllSelectedPlaylists(context)
                      : null,
                  icon: const Icon(Icons.download_rounded),
                  style: FilledButton.styleFrom(
                    backgroundColor: selectedCount > 0
                        ? colorScheme.primary
                        : colorScheme.surfaceContainerHighest,
                    foregroundColor: selectedCount > 0
                        ? colorScheme.onPrimary
                        : colorScheme.onSurfaceVariant,
                    padding: EdgeInsets.symmetric(
                      vertical: isDesktopPlatform ? 8 : 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    selectedCount > 0
                        ? context.l10n.bulkDownloadPlaylistsButton(
                            selectedCount,
                          )
                        : context.l10n.bulkDownloadSelectPlaylists,
                  ),
                ),
              ),

              const SizedBox(height: 8),

              SizedBox(
                width: double.infinity,
                child: ExpressiveButton(
                  onPressed: selectedCount > 0
                      ? () => _deleteSelectedPlaylists(context)
                      : null,
                  icon: const Icon(Icons.delete_outline),
                  style: FilledButton.styleFrom(
                    backgroundColor: selectedCount > 0
                        ? colorScheme.error
                        : colorScheme.surfaceContainerHighest,
                    foregroundColor: selectedCount > 0
                        ? colorScheme.onError
                        : colorScheme.onSurfaceVariant,
                    padding: EdgeInsets.symmetric(
                      vertical: isDesktopPlatform ? 8 : 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    selectedCount > 0
                        ? context.l10n.selectionDeletePlaylistsCount(
                            selectedCount,
                          )
                        : context.l10n.selectionSelectPlaylistsToDelete,
                  ),
                ),
              ),
            ],
    );
  }

  Future<void> _deleteSelected(List<UnifiedLibraryItem> allItems) =>
      deleteLibraryTracks(
        context,
        ref,
        _selectedItemsFromAll(allItems),
        isActive: () => mounted,
        onComplete: _exitSelectionMode,
      );

  String _cleanFilePath(String? filePath) {
    return DownloadedEmbeddedCoverResolver.cleanFilePath(filePath);
  }
}
