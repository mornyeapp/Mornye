part of 'queue_tab.dart';

/// Puts the cover of a collection on the front of its pocket.
typedef _PocketBuilder = Widget Function(Widget front);

extension _QueueTabCollectionItemWidgets on _QueueTabState {
  Widget _buildDownloadGridItem(
    BuildContext context,
    DownloadItem item,
    ColorScheme colorScheme,
  ) {
    final look = _songCellLook(context);
    final radius = look == null
        ? context.tokens.borderRadiusThumb
        : BorderRadius.circular(look.radius);

    final cover = LocalOrNetworkCoverImage(
      url: item.track.coverUrl ?? '',
      borderRadius: radius,
      placeholder: (_) => const TrackCoverPlaceholder(),
    );

    return TrackGridCard(
      onTap:
          item.status == DownloadStatus.failed ||
              item.status == DownloadStatus.skipped
          ? () => _showDownloadErrorDialog(context, item)
          : () async {
              // Keep a cancelled grid item available for retry.
              if (await _confirmCancelDownload(context, item) == true &&
                  mounted) {
                ref.read(downloadQueueProvider.notifier).cancelItem(item.id);
              }
            },
      onLongPress: () => _showDownloadItemMenu(context, item),
      onContextMenu: (position) =>
          _showDownloadItemMenu(context, item, position: position),
      semanticLabel: context.l10n.a11yTrackByArtist(
        item.track.name,
        item.track.artistName,
      ),
      cover: cover,
      overlays: _downloadOverlays(context, item, radius, 34, grid: true),
      coverRadius: look?.radius,
      named: look?.named ?? true,
      title: item.track.name,
      subtitle: Text(item.track.artistName),
    );
  }

  /// Only a grid shows a ring while queued and a badge after failure.
  /// Material keeps the switchers mounted to animate both transitions.
  List<Widget> _downloadOverlays(
    BuildContext context,
    DownloadItem item,
    BorderRadius radius,
    double size, {
    bool grid = false,
  }) {
    final material = materialRefreshedLayout(context);
    final colorScheme = Theme.of(context).colorScheme;
    final running =
        item.status == DownloadStatus.downloading ||
        item.status == DownloadStatus.finalizing ||
        (grid && item.status == DownloadStatus.queued);
    final failed = item.status == DownloadStatus.failed;
    Widget switcher(Object state, Widget child) =>
        material ? DownloadStateSwitcher(state: state, child: child) : child;
    return [
      if (material)
        _DownloadCoverScrim(shown: running, radius: radius)
      else if (running)
        ClipRRect(
          borderRadius: radius,
          child: ColoredBox(color: Colors.black.withValues(alpha: 0.45)),
        ),
      if (material || running)
        Center(
          child: switcher(
            running ? item.status : 'idle',
            running
                // The smallest covers are lower than the ring and its number.
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _DownloadCoverProgress(
                      size: size,
                      grid: grid,
                      determinate:
                          item.status == DownloadStatus.downloading &&
                          item.progress.clamp(0.0, 1.0) > 0,
                    ),
                  )
                : SizedBox.square(dimension: size),
          ),
        ),
      if (grid && (material || failed))
        PositionedDirectional(
          end: 4,
          top: 4,
          child: switcher(
            failed,
            failed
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
    required LibraryMetadataNavigation navigation,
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
            navigationItems: navigation.downloaded.items,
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
    final look = grid ? _songCellLook(context) : null;
    // The song takes over from the running download, scrim and all.
    final finished = _completionBridgeAt[item.id];
    final justFinished =
        finished != null &&
        DateTime.now().difference(finished) < const Duration(seconds: 1);
    final scrim = [
      if (justFinished && materialRefreshedLayout(context))
        _DownloadCoverScrim(
          leaving: true,
          shown: false,
          radius: !grid
              ? radius
              : look == null
              ? context.tokens.borderRadiusThumb
              : BorderRadius.circular(look.radius),
        ),
    ];
    if (!grid) {
      return TrackCard(
        onTap: onTap,
        onContextMenu: openMenu,
        leading: Stack(
          children: [
            Hero(
              tag: heroTag,
              transitionOnUserGestures: heroFollowsBackSwipe(context),
              child: cover,
            ),
            for (final scrim in scrim) Positioned.fill(child: scrim),
          ],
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
      coverRadius: look?.radius,
      named: look?.named ?? true,
      semanticLabel: context.l10n.a11yTrackByArtist(trackName, artistName),
      onTap: onTap,
      onContextMenu: openMenu,
      cover: Hero(
        tag: heroTag,
        transitionOnUserGestures: heroFollowsBackSwipe(context),
        child: cover,
      ),
      // A phone's covers carry no badges, here as in the cells after it.
      overlays: look != null
          ? scrim
          : [
              ...scrim,
              PositionedDirectional(
                end: 4,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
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
                    child: _buildLibraryQualityBadge(
                      context,
                      colorScheme,
                      quality,
                    ),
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
    void openMenu(Offset position) => _showOpenMenu(
      context,
      position,
      MenuSubject(title: title, subtitle: subtitle, icon: icon ?? Icons.folder),
      onTap,
    );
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
        onContextMenu: onContextMenu ?? openMenu,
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
            const RowChevron(),
          ],
        ),
      ),
    );
    return DesktopContextMenuRegion(
      onContextMenu: onContextMenu ?? openMenu,
      child: card,
    );
  }

  /// The desktop menu of a folder that offers nothing beyond opening it.
  void _showOpenMenu(
    BuildContext context,
    Offset position,
    MenuSubject subject,
    VoidCallback onOpen,
  ) => showContextMenu(
    context,
    position: position,
    subject: subject,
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
  ) => showDesktopPlaylistMenu(
    context,
    ref,
    playlist,
    position,
    onOpen: () => _openPlaylistById(playlist.id),
    onRename: (name) async {
      if (!mounted) return;
      await ref
          .read(libraryCollectionsProvider.notifier)
          .renamePlaylist(playlist.id, name);
    },
    onDelete: () async {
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
  );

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
    _PocketBuilder? pocket,
  }) {
    final cover =
        coverWidget ??
        (materialRefreshedLayout(context)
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
          (position) => _showOpenMenu(
            context,
            position,
            MenuSubject(
              title: title,
              subtitle: countLabel,
              icon: icon ?? Icons.folder,
            ),
            onTap,
          ),
      child: _buildCollectionGridCell(
        context: context,
        colorScheme: colorScheme,
        cover: cover,
        title: title,
        countLabel: countLabel,
        onTap: onTap,
        onLongPress: onLongPress,
        pocket: pocket,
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

  /// Whether a playlist's tile is drawn as the Albums page draws an album in
  /// Mornye on a phone or tablet.
  bool _mornyeTiles(BuildContext context) =>
      context.isMornye && !isDesktopPlatform;

  Widget _buildCollectionGridCell({
    required BuildContext context,
    required ColorScheme colorScheme,
    required Widget cover,
    required String title,
    required String countLabel,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    _PocketBuilder? pocket,
  }) {
    // A computer captions the tile as the album grid: two 13 pt lines.
    final desktop = context.isMornye && isDesktopPlatform;
    final dark = colorScheme.brightness == Brightness.dark;
    final tile = _mornyeTiles(context);
    if (materialRefreshedLayout(context)) {
      return _materialCollectionCell(
        context,
        cover: cover,
        title: title,
        countLabel: countLabel,
        onTap: onTap,
        onLongPress: onLongPress,
        pocket: pocket,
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
            SizedBox(
              height: desktop
                  ? 5
                  : tile
                  ? mornyeTileCaptionGap
                  : 6,
            ),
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
                  : tile
                  ? mornyeTileText.copyWith(color: colorScheme.onSurface)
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
                  : tile
                  ? mornyeTileText.copyWith(color: colorScheme.onSurfaceVariant)
                  : Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// A playlist tile in the Material style, captioned as the album cells: a
  /// square cover, or the [pocket] it is the front of, the name and its
  /// count.
  Widget _materialCollectionCell(
    BuildContext context, {
    required Widget cover,
    required String title,
    required String countLabel,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    _PocketBuilder? pocket,
  }) {
    final theme = Theme.of(context);
    final radius = _collectionRadius(context);
    return Semantics(
      button: true,
      label: context.l10n.a11yOpenTitleDetails(title, countLabel),
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      // It gives under a press, as Home's shelf tiles do, and its page grows
      // out of it.
      child: MornyeZoomSource(
        radius: radius,
        child: RowActionHost(
          child: ExpressivePressable.builder(
            builder: (context, pressed) => ShelfTileInk(
              onTap: onTap,
              onLongPress: onLongPress,
              onHighlightChanged: pressed,
              borderRadius: BorderRadius.circular(radius),
              hoverColor: isDesktopPlatform ? Colors.transparent : null,
              bare: pocket != null,
              child: _collectionCaption(
                theme,
                radius: radius,
                cover: _HoverShade(child: cover),
                title: title,
                countLabel: countLabel,
                pocket: pocket,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The corners of a Material collection tile.
  double _collectionRadius(BuildContext context) => _coverLibrary(context)
      ? _coverLook(context, _playlistColumns(context)).radius
      : materialTileCoverRadius;

  Widget _collectionCaption(
    ThemeData theme, {
    required double radius,
    required Widget cover,
    required String title,
    required String countLabel,
    _PocketBuilder? pocket,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (pocket != null)
          pocket(cover)
        else
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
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

  List<_CollectionEntry> _specialCollectionEntries(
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

  /// The early start of the page a non-playlist entry opens.
  Widget _specialPress(_CollectionEntryType type, Widget child) =>
      switch (type) {
        _CollectionEntryType.loved => CollectionPress.loved(child: child),
        _CollectionEntryType.wishlist => CollectionPress.wishlist(child: child),
        _ => child,
      };

  /// A playlist entry that accepts dragged tracks and outlines itself while
  /// one hovers, unless it answers in another way. [builder] gets the entry's
  /// tap and long-press actions and whether a track hovers.
  Widget _playlistDropTarget(
    BuildContext context,
    ColorScheme colorScheme,
    UserPlaylistCollection playlist,
    List<UnifiedLibraryItem> filteredUnifiedItems,
    Widget Function(
      BuildContext context,
      VoidCallback onTap,
      VoidCallback onLongPress,
      bool over,
    )
    builder, {
    bool outlined = true,
  }) {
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
        final child = CollectionPress.playlist(
          playlist.id,
          enabled: !_isPlaylistSelectionMode,
          child: builder(
            context,
            _isPlaylistSelectionMode
                ? () => _togglePlaylistSelection(playlist.id)
                : () => _openPlaylistById(playlist.id),
            _isPlaylistSelectionMode
                ? () => _togglePlaylistSelection(playlist.id)
                : () => _enterPlaylistSelectionMode(playlist.id),
            isHovering,
          ),
        );
        if (!outlined) return child;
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
          child: child,
        );
      },
    );
  }

  /// The front of a playlist's pocket, with its check while playlists are
  /// picked.
  Widget _checkedFront(
    ColorScheme colorScheme,
    Widget front, {
    required bool selected,
  }) => Stack(
    fit: StackFit.expand,
    children: [
      front,
      if (_isPlaylistSelectionMode && selected)
        ColoredBox(color: colorScheme.primary.withValues(alpha: 0.3)),
      PositionedDirectional(
        bottom: 10,
        end: 10,
        child: SelectionCheckSwap(
          shown: _isPlaylistSelectionMode,
          size: 24,
          check: AnimatedSelectionCheckbox(
            selected: selected,
            colorScheme: colorScheme,
            size: 24,
            unselectedColor: colorScheme.surface.withValues(alpha: 0.85),
          ),
        ),
      ),
    ],
  );

  Widget _buildAllTabGridCollectionItem({
    required BuildContext context,
    required ColorScheme colorScheme,
    required _CollectionEntry entry,
    required LibraryCollectionsState collectionState,
    List<UnifiedLibraryItem> filteredUnifiedItems = const [],
    bool pocket = false,
  }) {
    if (entry.type != _CollectionEntryType.playlist) {
      final (icon, color, title, count, onTap) = _specialCollection(
        context,
        entry.type,
        collectionState,
      );
      final newest = switch (entry.type) {
        _CollectionEntryType.loved => collectionState.loved,
        _CollectionEntryType.wishlist => collectionState.wishlist,
        _ => const <CollectionTrackEntry>[],
      };
      return _specialPress(
        entry.type,
        _buildCollectionGridItem(
          context: context,
          colorScheme: colorScheme,
          pocket: pocket
              ? (front) => PocketCell(
                  songs: [
                    for (final song in newest.take(PocketMotion.covers))
                      song.track,
                  ],
                  front: front,
                )
              : null,
          icon: icon,
          iconBgColor: color,
          glyphColor: _specialGlyphColor(colorScheme, entry.type),
          title: title,
          countLabel: entry.type == _CollectionEntryType.favoriteArtists
              ? context.l10n.collectionArtistCount(count)
              : context.l10n.collectionPlaylistTracks(count),
          onTap: onTap,
        ),
      );
    }
    final playlist = collectionState.playlists[entry.playlistIndex];
    final isSelected = _selectedPlaylistIds.contains(playlist.id);
    if (pocket) {
      return _playlistDropTarget(
        context,
        colorScheme,
        playlist,
        filteredUnifiedItems,
        outlined: false,
        (context, onTap, onLongPress, over) => _buildCollectionGridItem(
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
          pocket: (front) => Consumer(
            builder: (context, ref, _) => PocketCell(
              songs: watchPocketSongs(ref, playlist.id),
              over: over,
              name: 'playlist:${playlist.id}',
              radius: _collectionRadius(context),
              front: _checkedFront(colorScheme, front, selected: isSelected),
            ),
          ),
        ),
      );
    }
    return _playlistDropTarget(
      context,
      colorScheme,
      playlist,
      filteredUnifiedItems,
      (context, onTap, onLongPress, _) => Stack(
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
                        materialRefreshedLayout(context)
                            ? _collectionRadius(context)
                            : 8,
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
      return _specialPress(
        entry.type,
        _buildCollectionListItem(
          context: context,
          colorScheme: colorScheme,
          icon: icon,
          iconBgColor: color,
          glyphColor: _specialGlyphColor(colorScheme, entry.type),
          title: title,
          subtitle: '${context.l10n.collectionFoldersTitle} • $countText',
          onTap: onTap,
        ),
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
      (context, onTap, onLongPress, _) => SelectionShift(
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
