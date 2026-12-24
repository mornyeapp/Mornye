part of 'queue_tab.dart';

extension _QueueTabCollectionItemWidgets on _QueueTabState {
  Widget _buildDownloadGridItem(
    BuildContext context,
    DownloadItem item,
    ColorScheme colorScheme,
  ) {
    final radius = context.tokens.borderRadiusThumb;
    final isDownloading = item.status == DownloadStatus.downloading;
    final isFinalizing = item.status == DownloadStatus.finalizing;
    final isQueued = item.status == DownloadStatus.queued;
    final isFailed = item.status == DownloadStatus.failed;
    final progress = item.progress.clamp(0.0, 1.0);

    final cover = LocalOrNetworkCoverImage(
      url: item.track.coverUrl ?? '',
      borderRadius: radius,
      placeholder: (_) => const TrackCoverPlaceholder(),
    );

    final onTap = isFailed || item.status == DownloadStatus.skipped
        ? () => _showDownloadErrorDialog(context, item)
        : () => _confirmCancelDownload(context, item);

    return SmoothedProgressScope(
      value: item.progress,
      animate: _shouldAnimateDownloadProgress(context, item),
      child: TrackGridCard(
        onTap: onTap,
        onLongPress: () => _showDownloadItemMenu(context, item),
        onContextMenu: (position) =>
            _showDownloadItemMenu(context, item, position: position),
        semanticLabel: context.l10n.a11yTrackByArtist(
          item.track.name,
          item.track.artistName,
        ),
        cover: cover,
        overlays: materialRefreshedLayout(context)
            ? _downloadGridOverlays(item, radius, colorScheme)
            : [
                if (isDownloading || isFinalizing || isQueued)
                  ClipRRect(
                    borderRadius: radius,
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.45),
                    ),
                  ),
                if (isDownloading || isFinalizing || isQueued)
                  Center(
                    child: _DownloadCoverProgress(
                      size: 34,
                      grid: true,
                      determinate: isDownloading && progress > 0,
                    ),
                  ),
                if (isFailed)
                  PositionedDirectional(
                    end: 4,
                    top: 4,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: colorScheme.errorContainer,
                        shape: BoxShape.circle,
                      ),
                      child: AppIcon(
                        Icons.error_outline,
                        color: colorScheme.error,
                        size: 14,
                      ),
                    ),
                  ),
              ],
        title: item.track.name,
        subtitle: Text(item.track.artistName),
      ),
    );
  }

  /// A Material grid cell's scrim, ring and failure badge, which come and
  /// go through the download switcher as a row's control does.
  List<Widget> _downloadGridOverlays(
    DownloadItem item,
    BorderRadius radius,
    ColorScheme colorScheme,
  ) {
    final running =
        item.status == DownloadStatus.downloading ||
        item.status == DownloadStatus.finalizing ||
        item.status == DownloadStatus.queued;
    final failed = item.status == DownloadStatus.failed;
    return [
      _DownloadCoverScrim(shown: running, radius: radius),
      Center(
        child: DownloadStateSwitcher(
          state: running ? item.status : 'idle',
          child: running
              ? _DownloadCoverProgress(
                  size: 34,
                  grid: true,
                  determinate:
                      item.status == DownloadStatus.downloading &&
                      item.progress.clamp(0.0, 1.0) > 0,
                )
              : const SizedBox.square(dimension: 34),
        ),
      ),
      PositionedDirectional(
        end: 4,
        top: 4,
        child: DownloadStateSwitcher(
          state: failed,
          child: failed
              ? Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    shape: BoxShape.circle,
                  ),
                  child: AppIcon(
                    Icons.error_outline,
                    color: colorScheme.error,
                    size: 14,
                  ),
                )
              // The badge's own size, so its corner does not move.
              : const SizedBox.square(dimension: 22),
        ),
      ),
    ];
  }

  /// A completed download pinned above the Library until its row lands.
  Widget _buildBridgeItem(
    BuildContext context,
    DownloadItem item,
    ColorScheme colorScheme,
    DownloadHistoryItem? historyItem, {
    required bool grid,
    List<DownloadHistoryItem>? navigationItems,
    int? navigationIndex,
  }) {
    final track = item.track;
    final coverSize = grid ? null : _queueCoverSize();
    final radius = BorderRadius.circular(8);
    final unifiedItem = historyItem == null
        ? null
        : UnifiedLibraryItem.fromDownloadHistory(historyItem);
    final quality =
        unifiedItem?.qualityForMode(_libraryQualityLabelMode) ??
        buildCompletionBridgeFallbackQualityLabel(
          mode: _libraryQualityLabelMode,
          completedItemFilePath: item.filePath,
          storedQuality: track.audioQuality,
        );
    final playablePath = resolveCompletionBridgePlayablePath(
      historyFilePath: historyItem?.filePath,
      completedItemFilePath: item.filePath,
    );
    final cover = unifiedItem != null
        ? _buildUnifiedCoverImage(unifiedItem, colorScheme, coverSize)
        : LocalOrNetworkCoverImage(
            url: track.coverUrl ?? '',
            width: coverSize,
            height: coverSize,
            borderRadius: radius,
            placeholder: (_) =>
                TrackCoverPlaceholder(size: grid ? null : coverSize),
          );
    final heroTag = historyItem != null
        ? 'cover_lib_dl_${historyItem.id}'
        : 'cover_${item.id}';
    final trackName = historyItem?.trackName ?? track.name;
    final artistName = historyItem?.artistName ?? track.artistName;
    final albumName = historyItem?.albumName ?? track.albumName;
    final coverUrl = historyItem?.coverUrl ?? track.coverUrl ?? '';
    void openDetails() => historyItem != null
        ? _navigateToHistoryMetadataScreen(
            historyItem,
            navigationItems: navigationItems,
            navigationIndex: navigationIndex,
          )
        : _navigateToMetadataScreen(item);
    void play(String path) => _openFile(
      path,
      title: trackName,
      artist: artistName,
      album: albumName,
      coverUrl: coverUrl,
    );
    final playable = playablePath == null
        ? null
        : _completionBridgePlayableProbe.listenable(
            historyFilePath: historyItem?.filePath,
            completedItemFilePath: item.filePath,
          );
    // Plays only once the file is known to play; until then a tap opens.
    final onTap = songRowTap(
      ref,
      openDetails: openDetails,
      play: () {
        final result = playable?.value;
        final resolvedPath = result?.path;
        if (result?.status != CompletionBridgePlayableStatus.playable ||
            resolvedPath == null) {
          return openDetails();
        }
        _LibraryPlaybackButton.run(ref, (
          id: '',
          path: _cleanFilePath(resolvedPath),
        ), () => play(resolvedPath));
      },
    );
    final playback = playable == null
        ? null
        : ValueListenableBuilder<CompletionBridgePlayableResult>(
            valueListenable: playable,
            builder: (context, result, child) {
              final resolvedPath = result.path;
              if (result.status == CompletionBridgePlayableStatus.playable &&
                  resolvedPath != null) {
                return SongRowButton(
                  playButton: _LibraryPlaybackButton(
                    playbackKey: (id: '', path: _cleanFilePath(resolvedPath)),
                    playTooltip: context.l10n.a11yPlayTrackByArtist(
                      trackName,
                      artistName,
                    ),
                    onPlay: () => play(resolvedPath),
                    grid: grid,
                  ),
                  onOpenDetails: openDetails,
                  size: grid ? SongRowButtonSize.grid : SongRowButtonSize.list,
                );
              }
              if (result.status == CompletionBridgePlayableStatus.checking) {
                final indicator = AppLoadingIndicator(
                  size: grid ? 14 : 18,
                  strokeWidth: 2,
                  color: colorScheme.primary,
                  semanticLabel: context.l10n.queueCheckingDownloadedFile,
                );
                return grid
                    ? Container(
                        width: 28,
                        height: 28,
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: indicator,
                      )
                    : SizedBox.square(
                        dimension: context.tokens.minTouchTarget,
                        child: Center(child: indicator),
                      );
              }
              final icon = AppIcon(
                Icons.error_outline,
                color: colorScheme.error,
                size: grid ? 14 : 20,
              );
              return Tooltip(
                message: context.l10n.queueDownloadedFileMissing,
                child: grid
                    ? Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: colorScheme.errorContainer,
                          shape: BoxShape.circle,
                        ),
                        child: icon,
                      )
                    : icon,
              );
            },
          );
    void openMenu(Offset position) => _showDownloadItemMenu(
      context,
      item,
      position: position,
      completed: historyItem,
    );
    if (!grid) {
      return TrackCard(
        onTap: onTap,
        onContextMenu: openMenu,
        leading: Hero(
          tag: heroTag,
          transitionOnUserGestures: heroFollowsBackSwipe(context),
          child: cover,
        ),
        title: trackName,
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              artistName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (quality != null && quality.isNotEmpty) ...[
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _buildLibraryQualityBadge(
                  context,
                  colorScheme,
                  quality,
                  listStyle: true,
                ),
              ),
            ],
          ],
        ),
        trailing: playback,
      );
    }
    return TrackGridCard(
      semanticLabel: context.l10n.a11yTrackByArtist(trackName, artistName),
      onTap: onTap,
      onContextMenu: openMenu,
      cover: Hero(
        tag: heroTag,
        transitionOnUserGestures: heroFollowsBackSwipe(context),
        child: cover,
      ),
      overlays: [
        PositionedDirectional(
          end: 4,
          top: 4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: context.tokens.borderRadiusBadge,
            ),
            child: AppIcon(
              Icons.download_done,
              size: 12,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (quality != null && quality.isNotEmpty)
          PositionedDirectional(
            start: 4,
            end: 28,
            top: 4,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _buildLibraryQualityBadge(context, colorScheme, quality),
            ),
          ),
        if (playback != null)
          PositionedDirectional(end: 4, bottom: 4, child: playback),
      ],
      title: trackName,
      subtitle: Text(artistName),
    );
  }

  Widget _buildLibraryQualityBadge(
    BuildContext context,
    ColorScheme colorScheme,
    String quality, {
    bool listStyle = false,
  }) {
    final tokens = context.tokens;
    final isHighlightedQuality = shouldHighlightAudioQualityBadge(quality);
    final displayQuality = listStyle
        ? quality
        : formatLibraryGridAudioQualityLabel(quality);
    final isDetailed = isDetailedLibraryAudioQualityLabel(displayQuality);
    final label = Text(
      displayQuality,
      maxLines: 1,
      softWrap: false,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: isHighlightedQuality
            ? listStyle
                  ? colorScheme.onPrimaryContainer
                  : colorScheme.onPrimary
            : colorScheme.onSurfaceVariant,
        fontSize: isDetailed ? tokens.badgeFontSize - 1 : tokens.badgeFontSize,
        fontWeight: listStyle ? FontWeight.w500 : FontWeight.w600,
      ),
    );
    return Container(
      padding: tokens.badgePadding,
      decoration: BoxDecoration(
        color: isHighlightedQuality
            ? listStyle
                  ? colorScheme.primaryContainer
                  : colorScheme.primary
            : colorScheme.surfaceContainerHighest,
        borderRadius: tokens.borderRadiusBadge,
      ),
      child: !listStyle && isDetailed
          ? FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: label,
            )
          : label,
    );
  }

  Widget _buildCollectionListItem({
    required BuildContext context,
    required ColorScheme colorScheme,
    IconData? icon,
    Color? iconBgColor,
    Widget? coverWidget,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    ValueChanged<Offset>? onContextMenu,
    Color? glyphColor,
  }) {
    if (_touchLibrary(context)) {
      // A phone's box matches its song rows, with the page arrow.
      return TrackCard(
        dense: true,
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(materialRowCoverRadius),
          child: SizedBox.square(
            dimension: materialRowCoverSize,
            child:
                coverWidget ??
                _quietCollectionTile(
                  context,
                  icon ?? Icons.folder,
                  glyphColor ?? colorScheme.onSurfaceVariant,
                  materialRowCoverSize,
                ),
          ),
        ),
        title: title,
        subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const RowChevron(),
        onTap: onTap,
        onLongPress: onLongPress,
        onContextMenu:
            onContextMenu ??
            (position) => _showOpenMenu(context, position, onTap),
      );
    }
    final cover =
        coverWidget ??
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: context.isMornye
                ? iconBgColor ?? colorScheme.surfaceContainerHighest
                : colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: AppIcon(
            icon ?? Icons.folder,
            color: context.isMornye
                ? Colors.white
                : colorScheme.onSecondaryContainer,
            size: 28,
          ),
        );

    final card = AppContentCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      mornyeSurface: false,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            SizedBox(width: 56, height: 56, child: cover),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            AppIcon(
              Icons.chevron_right,
              color: colorScheme.onSurfaceVariant,
              size: 20,
            ),
          ],
        ),
      ),
    );
    return DesktopContextMenuRegion(
      onContextMenu:
          onContextMenu ??
          (position) => _showOpenMenu(context, position, onTap),
      child: card,
    );
  }

  /// The desktop menu of a folder that offers nothing beyond opening it.
  void _showOpenMenu(
    BuildContext context,
    Offset position,
    VoidCallback onOpen,
  ) => showContextMenu(
    context,
    position: position,
    groups: [
      [
        ContextMenuAction(
          icon: Icons.open_in_new,
          label: context.l10n.desktopMenuOpen,
          onSelected: onOpen,
        ),
      ],
    ],
  );

  /// The desktop menu of a playlist, as the sidebar's. Deleting a playlist
  /// outside the selection deletes only that playlist.
  void _showPlaylistMenu(
    BuildContext context,
    UserPlaylistCollection playlist,
    Offset position,
  ) {
    final l10n = context.l10n;
    final root = Navigator.of(context, rootNavigator: true).context;
    Future<void> play({required bool shuffle}) async {
      try {
        await playSavedPlaylist(ref, playlist.id, shuffle: shuffle);
      } catch (error) {
        if (root.mounted) showCannotOpenFileSnackBar(root, error);
      }
    }

    showContextMenu(
      context,
      position: position,
      groups: [
        [
          ContextMenuAction(
            icon: Icons.play_arrow_rounded,
            label: l10n.tooltipPlay,
            onSelected: () => play(shuffle: false),
          ),
          if (ref.read(playerUiEnabledProvider))
            ContextMenuAction(
              icon: Icons.shuffle,
              label: l10n.actionShuffle,
              onSelected: () => play(shuffle: true),
            ),
          ...trackListQueueActions(
            root,
            ref,
            () => savedPlaylistTracks(ref, playlist.id),
          ),
        ],
        [
          ContextMenuAction(
            icon: Icons.open_in_new,
            label: l10n.desktopMenuOpen,
            onSelected: () => _openPlaylistById(playlist.id),
          ),
          ContextMenuAction(
            icon: Icons.edit_outlined,
            label: l10n.collectionRenamePlaylist,
            onSelected: () async {
              final name = await promptPlaylistName(
                root,
                title: l10n.collectionRenamePlaylist,
                confirmLabel: l10n.dialogSave,
                initialName: playlist.name,
              );
              final trimmed = name?.trim() ?? '';
              if (trimmed.isEmpty || !mounted) return;
              await ref
                  .read(libraryCollectionsProvider.notifier)
                  .renamePlaylist(playlist.id, trimmed);
            },
          ),
          homePinMenuAction(
            context,
            ref,
            HomePin.playlist(id: playlist.id, name: playlist.name),
          ),
        ],
        [
          ContextMenuAction(
            icon: Icons.delete_outline,
            label: l10n.collectionDeletePlaylist,
            destructive: true,
            onSelected: () async {
              final selected = _selectedPlaylistIds.contains(playlist.id);
              if (!selected) {
                _exitPlaylistSelectionMode();
                _enterPlaylistSelectionMode(playlist.id);
              }
              await _deleteSelectedPlaylists(this.context);
              // Cancelled: leave the selection that only this menu started.
              if (!selected && mounted && _isPlaylistSelectionMode) {
                _exitPlaylistSelectionMode();
              }
            },
          ),
        ],
      ],
    );
  }

  Widget _buildCollectionGridItem({
    required BuildContext context,
    required ColorScheme colorScheme,
    IconData? icon,
    Color? iconBgColor,
    Widget? coverWidget,
    required String title,
    required String countLabel,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    ValueChanged<Offset>? onContextMenu,
    Color? glyphColor,
  }) {
    final cover =
        coverWidget ??
        (_touchLibrary(context)
            ? _quietCollectionTile(
                context,
                icon ?? Icons.folder,
                glyphColor ?? colorScheme.onSurfaceVariant,
              )
            : null) ??
        Container(
          decoration: BoxDecoration(
            color: context.isMornye
                ? iconBgColor ?? colorScheme.surfaceContainerHighest
                : colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: AppIcon(
            icon ?? Icons.folder,
            color: context.isMornye
                ? Colors.white
                : colorScheme.onSecondaryContainer,
            size: 40,
          ),
        );

    return DesktopContextMenuRegion(
      onContextMenu:
          onContextMenu ??
          (position) => _showOpenMenu(context, position, onTap),
      child: _buildCollectionGridCell(
        context: context,
        colorScheme: colorScheme,
        cover: cover,
        title: title,
        countLabel: countLabel,
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }

  /// A phone's neutral tile keeps a built-in collection's identity in its
  /// glyph alone, in a scheme role.
  Color _specialGlyphColor(ColorScheme colors, _CollectionEntryType type) =>
      switch (type) {
        _CollectionEntryType.loved => colors.primary,
        _CollectionEntryType.wishlist => colors.tertiary,
        _ => colors.error,
      };

  /// A Material phone's tile for a collection without artwork: the quiet
  /// fill, with only the glyph in [glyphColor].
  Widget _quietCollectionTile(
    BuildContext context,
    IconData icon,
    Color glyphColor, [
    double? size,
  ]) => Container(
    width: size,
    height: size,
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    alignment: Alignment.center,
    child: AppIcon(icon, color: glyphColor, size: size == null ? 40 : size / 2),
  );

  Widget _buildCollectionGridCell({
    required BuildContext context,
    required ColorScheme colorScheme,
    required Widget cover,
    required String title,
    required String countLabel,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    // A computer captions the tile as the album grid: two 13 pt lines.
    final desktop = context.isMornye && isDesktopPlatform;
    final dark = colorScheme.brightness == Brightness.dark;
    if (_touchLibrary(context)) {
      return _phoneCollectionCell(
        context,
        cover: cover,
        title: title,
        countLabel: countLabel,
        onTap: onTap,
        onLongPress: onLongPress,
      );
    }
    return Semantics(
      button: true,
      // Reads the count as the card shows it: tracks or artists.
      label: context.l10n.a11yOpenTitleDetails(title, countLabel),
      // The label says it all: the texts under it are not read again.
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      child: TvTapTarget(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: cover,
              ),
            ),
            SizedBox(height: desktop ? 5 : 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              // Mornye's small body text is the secondary colour.
              style: desktop
                  ? TextStyle(
                      fontSize: 13,
                      height: 16 / 13,
                      fontWeight: FontWeight.w500,
                      color: dark ? Colors.white : colorScheme.onSurface,
                    )
                  : Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurface,
                    ),
            ),
            Text(
              // Songs or artists, as the list rows of the same tiles say.
              countLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: desktop
                  ? TextStyle(
                      fontSize: 13,
                      height: 16 / 13,
                      color: dark
                          ? const Color(0xffa9a9a9)
                          : colorScheme.onSurfaceVariant,
                    )
                  : Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// A playlist tile on a Material phone, captioned as the album cells: a
  /// square cover, the name and its count.
  Widget _phoneCollectionCell(
    BuildContext context, {
    required Widget cover,
    required String title,
    required String countLabel,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: context.l10n.a11yOpenTitleDetails(title, countLabel),
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      // It gives under a press, as Home's shelf tiles do, and its page grows
      // out of it.
      child: MornyeZoomSource(
        radius: materialTileCoverRadius,
        child: ExpressivePressable.builder(
          builder: (context, pressed) => ShelfTileInk(
            onTap: onTap,
            onLongPress: onLongPress,
            onHighlightChanged: pressed,
            borderRadius: BorderRadius.circular(materialTileCoverRadius),
            child: _phoneCollectionCaption(
              theme,
              cover: cover,
              title: title,
              countLabel: countLabel,
            ),
          ),
        ),
      ),
    );
  }

  Widget _phoneCollectionCaption(
    ThemeData theme, {
    required Widget cover,
    required String title,
    required String countLabel,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(materialTileCoverRadius),
            child: cover,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface,
          ),
        ),
        Text(
          countLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  List<_CollectionEntry> _getVisibleCollectionEntries(
    LibraryCollectionsState collectionState,
  ) {
    final entries = <_CollectionEntry>[];
    if (collectionState.wishlistCount > 0) {
      entries.add(_CollectionEntry.wishlist);
    }
    if (collectionState.lovedCount > 0) {
      entries.add(_CollectionEntry.loved);
    }
    if (collectionState.favoriteArtistCount > 0) {
      entries.add(_CollectionEntry.favoriteArtists);
    }
    for (var i = 0; i < collectionState.playlists.length; i++) {
      entries.add(_CollectionEntry.playlist(i));
    }
    return entries;
  }

  /// Icon, tile color, title, count and folder of a non-playlist entry.
  (IconData, Color, String, int, VoidCallback) _specialCollection(
    BuildContext context,
    _CollectionEntryType type,
    LibraryCollectionsState collectionState,
  ) => switch (type) {
    _CollectionEntryType.wishlist => (
      Icons.add_circle_outline,
      const Color(0xFF1DB954),
      context.l10n.collectionWishlist,
      collectionState.wishlistCount,
      _openWishlistFolder,
    ),
    _CollectionEntryType.loved => (
      Icons.favorite,
      const Color(0xFF8C67AC),
      context.l10n.collectionLoved,
      collectionState.lovedCount,
      _openLovedFolder,
    ),
    _ => (
      Icons.person,
      const Color(0xFFE91E63),
      context.l10n.collectionFavoriteArtists,
      collectionState.favoriteArtistCount,
      _openFavoriteArtistsFolder,
    ),
  };

  /// A playlist entry that accepts dragged tracks and outlines itself while
  /// one hovers. [builder] gets the entry's tap and long-press actions.
  Widget _playlistDropTarget(
    BuildContext context,
    ColorScheme colorScheme,
    UserPlaylistCollection playlist,
    List<UnifiedLibraryItem> filteredUnifiedItems,
    Widget Function(
      BuildContext context,
      VoidCallback onTap,
      VoidCallback onLongPress,
    )
    builder,
  ) {
    return DragTarget<UnifiedLibraryItem>(
      onWillAcceptWithDetails: (_) => !_isPlaylistSelectionMode,
      onAcceptWithDetails: (details) {
        _onTrackDroppedOnPlaylist(
          context,
          details.data,
          playlist.id,
          playlist.name,
          allItems: filteredUnifiedItems,
        );
      },
      builder: (context, candidateData, rejectedData) {
        final isHovering = candidateData.isNotEmpty;
        final tint = AppMotion.effectsFast(
          context,
          const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
        );
        return AnimatedContainer(
          duration: tint.duration,
          curve: tint.curve,
          decoration: isHovering
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colorScheme.primary, width: 2),
                  color: colorScheme.primary.withValues(alpha: 0.1),
                )
              : null,
          child: builder(
            context,
            _isPlaylistSelectionMode
                ? () => _togglePlaylistSelection(playlist.id)
                : () => _openPlaylistById(playlist.id),
            _isPlaylistSelectionMode
                ? () => _togglePlaylistSelection(playlist.id)
                : () => _enterPlaylistSelectionMode(playlist.id),
          ),
        );
      },
    );
  }

  Widget _buildAllTabGridCollectionItem({
    required BuildContext context,
    required ColorScheme colorScheme,
    required _CollectionEntry entry,
    required LibraryCollectionsState collectionState,
    List<UnifiedLibraryItem> filteredUnifiedItems = const [],
  }) {
    if (entry.type != _CollectionEntryType.playlist) {
      final (icon, color, title, count, onTap) = _specialCollection(
        context,
        entry.type,
        collectionState,
      );
      return _buildCollectionGridItem(
        context: context,
        colorScheme: colorScheme,
        icon: icon,
        iconBgColor: color,
        glyphColor: _specialGlyphColor(colorScheme, entry.type),
        title: title,
        countLabel: entry.type == _CollectionEntryType.favoriteArtists
            ? context.l10n.collectionArtistCount(count)
            : context.l10n.collectionPlaylistTracks(count),
        onTap: onTap,
      );
    }
    final playlist = collectionState.playlists[entry.playlistIndex];
    final isSelected = _selectedPlaylistIds.contains(playlist.id);
    return _playlistDropTarget(
      context,
      colorScheme,
      playlist,
      filteredUnifiedItems,
      (context, onTap, onLongPress) => Stack(
        children: [
          _buildCollectionGridItem(
            context: context,
            colorScheme: colorScheme,
            coverWidget: _buildPlaylistCover(context, playlist, colorScheme),
            title: playlist.name,
            countLabel: context.l10n.collectionPlaylistTracks(
              playlist.trackCount,
            ),
            onTap: onTap,
            onLongPress: onLongPress,
            onContextMenu: (position) =>
                _showPlaylistMenu(context, playlist, position),
          ),
          if (_isPlaylistSelectionMode)
            Positioned(
              left: 0,
              top: 0,
              right: 0,
              child: IgnorePointer(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    decoration: BoxDecoration(
                      color: isSelected
                          ? colorScheme.primary.withValues(alpha: 0.3)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(
                        _touchLibrary(context) ? materialTileCoverRadius : 8,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_isPlaylistSelectionMode || materialRefreshedLayout(context))
            PositionedDirectional(
              top: 4,
              end: 4,
              child: IgnorePointer(
                child: SelectionCheckSwap(
                  shown: _isPlaylistSelectionMode,
                  size: 20,
                  check: AnimatedSelectionCheckbox(
                    selected: isSelected,
                    colorScheme: colorScheme,
                    size: 20,
                    unselectedColor: colorScheme.surface.withValues(
                      alpha: 0.85,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAllTabListCollectionItem({
    required BuildContext context,
    required ColorScheme colorScheme,
    required _CollectionEntry entry,
    required LibraryCollectionsState collectionState,
    List<UnifiedLibraryItem> filteredUnifiedItems = const [],
  }) {
    if (entry.type != _CollectionEntryType.playlist) {
      final (icon, color, title, count, onTap) = _specialCollection(
        context,
        entry.type,
        collectionState,
      );
      final countText = entry.type == _CollectionEntryType.favoriteArtists
          ? context.l10n.collectionArtistCount(count)
          : context.l10n.collectionPlaylistTracks(count);
      return _buildCollectionListItem(
        context: context,
        colorScheme: colorScheme,
        icon: icon,
        iconBgColor: color,
        glyphColor: _specialGlyphColor(colorScheme, entry.type),
        title: title,
        subtitle: '${context.l10n.collectionFoldersTitle} • $countText',
        onTap: onTap,
      );
    }
    final playlist = collectionState.playlists[entry.playlistIndex];
    final isSelected = _selectedPlaylistIds.contains(playlist.id);
    return _playlistDropTarget(
      context,
      colorScheme,
      playlist,
      filteredUnifiedItems,
      // The row makes room for its check as the song rows do.
      (context, onTap, onLongPress) => SelectionShift(
        selecting: _isPlaylistSelectionMode,
        width: context.tokens.minTouchTarget,
        child: Row(
          children: [
            if (_isPlaylistSelectionMode)
              Semantics(
                button: true,
                checked: isSelected,
                label: playlist.name,
                child: TvTapTarget(
                  onTap: () => _togglePlaylistSelection(playlist.id),
                  behavior: HitTestBehavior.opaque,
                  child: ConstrainedBox(
                    constraints: BoxConstraints.tightFor(
                      width: context.tokens.minTouchTarget,
                      height: context.tokens.minTouchTarget,
                    ),
                    child: Center(
                      child: AnimatedSelectionCheckbox(
                        selected: isSelected,
                        colorScheme: colorScheme,
                        size: 24,
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: _buildCollectionListItem(
                context: context,
                colorScheme: colorScheme,
                coverWidget: _buildPlaylistCover(
                  context,
                  playlist,
                  colorScheme,
                  _touchLibrary(context) ? materialRowCoverSize : 56,
                ),
                title: playlist.name,
                subtitle: context.l10n.collectionPlaylistTracks(
                  playlist.trackCount,
                ),
                onTap: onTap,
                onLongPress: onLongPress,
                onContextMenu: (position) =>
                    _showPlaylistMenu(context, playlist, position),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
