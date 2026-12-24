part of 'home_tab.dart';

/// A recent's cover on a Material phone, as the Search result rows.
const _homeRecentPhoneCoverSize = 52.0;
const _homeRecentPhoneCoverRadius = 10.0;

extension _HomeTabRecentUI on _HomeTabState {
  /// The Mornye desktop Search page lays recents out as a horizontal card shelf.
  bool get _recentAccessAsCards =>
      context.isMornye &&
      isDesktopPlatform &&
      widget.mode == HomeTabMode.search;

  Widget _buildRecentAccess(_RecentAccessView view, ColorScheme colorScheme) {
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _buildRecentAccessHeader(view, colorScheme)),
        if (view.uniqueItems.isNotEmpty && _recentAccessAsCards)
          _buildSearchDesktopTileShelf(
            view.uniqueItems.length,
            key: const ValueKey('recent-access-cards'),
            (context, index) {
              final item = view.uniqueItems[index];
              return KeyedSubtree(
                key: ValueKey('${item.type.name}:${item.id}'),
                child: _buildRecentAccessDesktopTile(
                  item,
                  colorScheme,
                  view.downloadFilePathByRecentKey,
                ),
              );
            },
          )
        else if (view.uniqueItems.isNotEmpty &&
            isDesktopPlatform &&
            _plainSearchRows(context))
          SliverPadding(
            padding:
                const EdgeInsets.fromLTRB(8, 0, 8, 8) +
                EdgeInsets.symmetric(horizontal: homeContentInset(context)),
            sliver: SliverLayoutInfoBuilder<int>(
              select: (constraints) =>
                  _recentColumns(constraints.crossAxisExtent),
              builder: (context, columns) =>
                  _recentRuns(view, colorScheme, columns),
            ),
          )
        else if (view.uniqueItems.isNotEmpty)
          SliverPadding(
            // Material rows are one connected run that sets its edges.
            padding:
                (_plainSearchRows(context)
                    ? const EdgeInsets.only(bottom: 8)
                    : const EdgeInsets.fromLTRB(16, 0, 16, 8)) +
                EdgeInsets.symmetric(horizontal: homeContentInset(context)),
            sliver: SliverList.builder(
              itemCount: view.uniqueItems.length,
              itemBuilder: (context, index) {
                final item = view.uniqueItems[index];
                final row = _buildRecentAccessItem(
                  item,
                  colorScheme,
                  view.downloadFilePathByRecentKey,
                );
                return KeyedSubtree(
                  key: ValueKey('${item.type.name}:${item.id}'),
                  child: _plainSearchRows(context)
                      ? ConnectedGroupRow(
                          index: index,
                          count: view.uniqueItems.length,
                          pressable: true,
                          child: row,
                        )
                      : row,
                );
              },
            ),
          ),
      ],
    );
  }

  /// How many runs a computer sets the recents in across [width], as the
  /// Library's Genres: two from 840, three from 1400.
  int _recentColumns(double width) => width >= 1400
      ? 3
      : width >= 840
      ? 2
      : 1;

  /// A computer's recents in [columns] connected runs, read across, 16 apart.
  Widget _recentRuns(
    _RecentAccessView view,
    ColorScheme colorScheme,
    int columns,
  ) {
    final items = view.uniqueItems;
    final lines = (items.length + columns - 1) ~/ columns;
    return SliverList.builder(
      itemCount: lines,
      itemBuilder: (context, line) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var column = 0; column < columns; column++)
            Expanded(
              child: switch (line * columns + column) {
                final index when index < items.length => KeyedSubtree(
                  key: ValueKey('${items[index].type.name}:${items[index].id}'),
                  child: ConnectedGroupRow(
                    index: line,
                    count: (items.length - column + columns - 1) ~/ columns,
                    pressable: true,
                    side: 8,
                    child: _buildRecentAccessItem(
                      items[index],
                      colorScheme,
                      view.downloadFilePathByRecentKey,
                    ),
                  ),
                ),
                _ => const SizedBox.shrink(),
              },
            ),
        ],
      ),
    );
  }

  Widget _buildRecentAccessHeader(
    _RecentAccessView view,
    ColorScheme colorScheme,
  ) {
    final uniqueItems = view.uniqueItems;
    final hasHiddenDownloads = view.hasHiddenDownloads;

    // The desktop page: a 15 pt heading with Clear All as small accent text,
    // and a gray line while there is nothing yet.
    if (_recentAccessAsCards) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SearchDesktopHeading(
            title: context.l10n.searchRecentlySearched,
            trailing: uniqueItems.isEmpty
                ? null
                : _SearchDesktopTextAction(
                    label: context.l10n.dialogClearAll,
                    onPressed: _confirmClearRecentAccess,
                  ),
          ),
          if (uniqueItems.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 20),
              child: Column(
                children: [
                  Text(
                    context.l10n.recentEmpty,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      letterSpacing: 0,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (hasHiddenDownloads) ...[
                    const SizedBox(height: 6),
                    _SearchDesktopTextAction(
                      label: context.l10n.recentShowAllDownloads,
                      onPressed: () => ref
                          .read(recentAccessProvider.notifier)
                          .clearHiddenDownloads(),
                    ),
                  ],
                ],
              ),
            ),
        ],
      );
    }

    // Material: the section heading style and a quiet Clear all;
    // the run below starts 4 of the 12 under the heading.
    final phone = _plainSearchRows(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: searchSectionEdge(context) + (phone ? _plainHeadingInset : 0),
        top: 8,
        end: (phone ? 4 : 16) + homeContentInset(context),
        bottom: uniqueItems.isEmpty ? 8 : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (phone)
                Flexible(
                  child: Semantics(
                    header: true,
                    child: Text(
                      context.l10n.homeRecent,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                )
              else
                Semantics(
                  header: true,
                  child: Text(
                    context.l10n.homeRecent,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (uniqueItems.isNotEmpty)
                ExpressiveButton(
                  text: true,
                  onPressed: _confirmClearRecentAccess,
                  child: Text(
                    context.l10n.dialogClearAll,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: phone
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (uniqueItems.isEmpty && phone)
            // One boxed row where the recents would run.
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 4, end: 12),
              child: EmptyState(
                inline: true,
                icon: hasHiddenDownloads ? Icons.visibility_off : Icons.history,
                title: context.l10n.recentEmpty,
                action: hasHiddenDownloads
                    ? ExpressiveButton(
                        tonal: true,
                        onPressed: () => ref
                            .read(recentAccessProvider.notifier)
                            .clearHiddenDownloads(),
                        icon: const Icon(Icons.visibility, size: 18),
                        child: Text(context.l10n.recentShowAllDownloads),
                      )
                    : null,
              ),
            )
          else if (uniqueItems.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(
                      hasHiddenDownloads ? Icons.visibility_off : Icons.history,
                      size: 48,
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      context.l10n.recentEmpty,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (hasHiddenDownloads) ...[
                      const SizedBox(height: 16),
                      ExpressiveButton(
                        outlined: true,
                        onPressed: () {
                          ref
                              .read(recentAccessProvider.notifier)
                              .clearHiddenDownloads();
                        },
                        icon: const Icon(Icons.visibility, size: 18),
                        child: Text(context.l10n.recentShowAllDownloads),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Clears the recents after asking, since it cannot be undone.
  Future<void> _confirmClearRecentAccess() async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AppAlertDialog(
        title: Text(dialogContext.l10n.dialogClearAll),
        content: Text(dialogContext.l10n.recentClearAllMessage),
        actions: [
          AppDialogAction(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.l10n.dialogCancel),
          ),
          AppDialogAction(
            filled: true,
            isDestructive: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.l10n.dialogClearAll),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(recentAccessProvider.notifier).clearHistory();
  }

  (IconData, String) _recentAccessType(
    RecentAccessItem item,
  ) => switch (item.type) {
    RecentAccessType.artist => (Icons.person, context.l10n.recentTypeArtist),
    RecentAccessType.album => (Icons.album, context.l10n.recentTypeAlbum),
    RecentAccessType.track => (Icons.music_note, context.l10n.recentTypeSong),
    RecentAccessType.playlist => (
      Icons.playlist_play,
      context.l10n.recentTypePlaylist,
    ),
  };

  String _recentAccessSubtitle(RecentAccessItem item, String typeLabel) {
    // A downloaded entry is always a song.
    final label = item.providerId == 'download'
        ? context.l10n.recentTypeSong
        : typeLabel;
    final subtitle = item.subtitle;
    return subtitle != null ? '$label • $subtitle' : label;
  }

  static String _recentKey(RecentAccessItem item) =>
      '${item.type.name}:${item.id}';

  void _removeRecentAccessItem(RecentAccessItem item) {
    final notifier = ref.read(recentAccessProvider.notifier);
    if (item.providerId == 'download') {
      notifier.hideDownloadFromRecents(item.id);
    } else {
      notifier.removeItem(item);
    }
  }

  Widget _buildRecentAccessCover(
    RecentAccessItem item,
    ColorScheme colorScheme,
    Map<String, String> downloadFilePathByRecentKey, {
    required IconData fallbackIcon,
    required double radius,
    double? size,
  }) {
    size ??= context.tokens.coverList;
    return DownloadableCover(
      coverUrl: item.imageUrl,
      baseName: item.subtitle == null
          ? item.name
          : '${item.subtitle} - ${item.name}',
      child: _DownloadedOrRemoteCover(
        downloadedFilePath: item.providerId == 'download'
            ? downloadFilePathByRecentKey[_recentKey(item)]
            : null,
        imageUrl: item.imageUrl,
        width: size,
        height: size,
        borderRadius: BorderRadius.circular(
          item.type == RecentAccessType.artist ? size / 2 : radius,
        ),
        fallbackIcon: fallbackIcon,
        colorScheme: colorScheme,
      ),
    );
  }

  /// A recent on the Mornye desktop Search page: a filled tile whose right
  /// click, and a song's More dots, offer Remove.
  Widget _buildRecentAccessDesktopTile(
    RecentAccessItem item,
    ColorScheme colorScheme,
    Map<String, String> downloadFilePathByRecentKey,
  ) {
    final (typeIcon, typeLabel) = _recentAccessType(item);
    const size = _SearchDesktopTile.artworkSize;
    final downloadedFilePath = item.providerId == 'download'
        ? downloadFilePathByRecentKey[_recentKey(item)]
        : null;
    return _SearchDesktopTile(
      artwork: DownloadableCover(
        coverUrl: item.imageUrl,
        baseName: item.subtitle == null
            ? item.name
            : '${item.subtitle} - ${item.name}',
        child: _DownloadedOrRemoteCover(
          downloadedFilePath: downloadedFilePath,
          imageUrl: item.imageUrl,
          width: size,
          height: size,
          borderRadius: BorderRadius.zero,
          fallbackIcon: typeIcon,
          colorScheme: colorScheme,
        ),
      ),
      round: item.type == RecentAccessType.artist,
      chevron: item.type != RecentAccessType.track,
      title: item.name,
      subtitle: _recentAccessSubtitle(item, typeLabel),
      onTap: () => _navigateToRecentItem(
        item,
        filePath: downloadFilePathByRecentKey[_recentKey(item)],
      ),
      onMenu: (anchor) => showMornyeContextMenu<void>(
        context: context,
        anchor: anchor,
        builder: (menuContext) => MornyeContextMenu(
          dense: true,
          groups: [
            [
              MornyeMenuAction(
                icon: null,
                label: menuContext.l10n.dialogRemove,
                destructive: true,
                onPressed: () {
                  Navigator.pop(menuContext);
                  _removeRecentAccessItem(item);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRecentAccessItem(
    RecentAccessItem item,
    ColorScheme colorScheme,
    Map<String, String> downloadFilePathByRecentKey,
  ) {
    final (typeIcon, typeLabel) = _recentAccessType(item);
    final isDownloaded = item.providerId == 'download';

    if (_plainSearchRows(context)) {
      return _buildRecentAccessPhoneRow(
        item,
        colorScheme,
        downloadFilePathByRecentKey,
        typeIcon: typeIcon,
        typeLabel: typeLabel,
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: () => _navigateToRecentItem(
          item,
          filePath: downloadFilePathByRecentKey[_recentKey(item)],
        ),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            children: [
              _buildRecentAccessCover(
                item,
                colorScheme,
                downloadFilePathByRecentKey,
                fallbackIcon: typeIcon,
                radius: 4,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _recentAccessSubtitle(item, typeLabel),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: isDownloaded
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              AppIconButton(
                tooltip: context.l10n.actionDismiss,
                icon: Icon(
                  Icons.close,
                  size: 20,
                  color: colorScheme.onSurfaceVariant,
                ),
                onPressed: () => _removeRecentAccessItem(item),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A recent on a Material phone: a boxed row of the recents' connected
  /// run with a 52dp cover, one quiet supporting line and Dismiss as its
  /// one control.
  Widget _buildRecentAccessPhoneRow(
    RecentAccessItem item,
    ColorScheme colorScheme,
    Map<String, String> downloadFilePathByRecentKey, {
    required IconData typeIcon,
    required String typeLabel,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => _navigateToRecentItem(
        item,
        filePath: downloadFilePathByRecentKey[_recentKey(item)],
      ),
      child: Padding(
        padding: _boxedRowPadding,
        child: Row(
          children: [
            _buildRecentAccessCover(
              item,
              colorScheme,
              downloadFilePathByRecentKey,
              fallbackIcon: typeIcon,
              radius: _homeRecentPhoneCoverRadius,
              size: _homeRecentPhoneCoverSize,
            ),
            SizedBox(width: context.tokens.gapMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    _recentAccessSubtitle(item, typeLabel),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            AppIconButton(
              tooltip: context.l10n.actionDismiss,
              icon: Icon(
                Icons.close,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
              onPressed: () => _removeRecentAccessItem(item),
            ),
          ],
        ),
      ),
    );
  }

  bool _isEnabledMetadataExtension(String? providerId) {
    final normalized = providerId?.trim();
    if (normalized == null || normalized.isEmpty) return false;

    return ref
        .read(extensionProvider)
        .extensions
        .any(
          (ext) =>
              ext.enabled && ext.hasMetadataProvider && ext.id == normalized,
        );
  }

  /// Opens [item]; [filePath] is the file of a downloaded recent.
  Future<void> _navigateToRecentItem(
    RecentAccessItem item, {
    String? filePath,
  }) async {
    _searchFocusNode.unfocus();

    switch (item.type) {
      case RecentAccessType.artist:
        if (_isEnabledMetadataExtension(item.providerId)) {
          pushPage<void>(
            context,
            (context) => ExtensionArtistScreen(
              extensionId: item.providerId!,
              artistId: item.id,
              artistName: item.name,
              coverUrl: item.imageUrl,
            ),
          );
        } else {
          pushPage<void>(
            context,
            (context) => ArtistScreen(
              artistId: item.id,
              artistName: item.name,
              coverUrl: item.imageUrl,
            ),
          );
        }
        return;
      case RecentAccessType.album:
        if (item.providerId == 'download') {
          pushPage<void>(
            context,
            (context) => DownloadedAlbumScreen(
              albumName: item.name,
              artistName: item.subtitle ?? '',
              coverUrl: item.imageUrl,
            ),
          );
        } else if (_isEnabledMetadataExtension(item.providerId)) {
          pushPage<void>(
            context,
            (context) => ExtensionAlbumScreen(
              extensionId: item.providerId!,
              albumId: item.id,
              albumName: item.name,
              coverUrl: item.imageUrl,
            ),
          );
        } else {
          pushPage<void>(
            context,
            (context) => AlbumScreen(
              albumId: item.id,
              albumName: item.name,
              coverUrl: item.imageUrl,
            ),
          );
        }
        return;
      case RecentAccessType.track:
        // The file first: songs sent over Link have no source id.
        final history = ref.read(downloadHistoryProvider.notifier);
        final historyItem =
            (filePath == null
                ? null
                : await history.getByFilePathAsync(filePath)) ??
            await history.getBySpotifyIdAsync(item.id);
        if (!mounted) return;
        if (historyItem != null) {
          _navigateToMetadataScreen(historyItem);
        } else {
          showAppSnackBar(
            context,
            content: Text(context.l10n.snackbarFileNotFound),
          );
        }
        return;
      case RecentAccessType.playlist:
        if (item.id.trim().isEmpty) {
          showAppSnackBar(
            context,
            content: Text(context.l10n.recentPlaylistInfo(item.name)),
          );
          return;
        }

        if (_isEnabledMetadataExtension(item.providerId)) {
          pushPage<void>(
            context,
            (context) => ExtensionPlaylistScreen(
              extensionId: item.providerId!,
              playlistId: item.id,
              playlistName: item.name,
              coverUrl: item.imageUrl,
            ),
          );
        } else {
          pushPage<void>(
            context,
            (context) => PlaylistScreen(
              playlistName: item.name,
              coverUrl: item.imageUrl,
              tracks: const [],
              playlistId: item.id,
              metadataProviderId: item.providerId,
            ),
          );
        }
        return;
    }
  }

  Future<void> _navigateToMetadataScreen(
    DownloadHistoryItem item, {
    List<DownloadHistoryItem>? navigationItems,
    int? navigationIndex,
  }) async {
    final navigator = Navigator.of(context);
    final embeddedCoverPath =
        await DownloadedEmbeddedCoverResolver.resolveOrExtract(
          item.filePath,
          onChanged: _onEmbeddedCoverChanged,
        );
    if (!mounted) return;
    final artworkSource = embeddedCoverPath ?? item.coverUrl;
    if (embeddedCoverPath == null) {
      precacheCoverImage(context, item.coverUrl);
    }
    final backdropReady = precacheMetadataBackdrop(context, artworkSource);
    final beforeModTime =
        await DownloadedEmbeddedCoverResolver.readFileModTimeMillis(
          item.filePath,
        );
    await backdropReady;
    if (!mounted) return;
    final result = await navigator.push(
      slidePageRoute<bool>(
        page: TrackMetadataScreen(
          item: item,
          historyNavigationItems: navigationItems,
          navigationIndex: navigationIndex,
        ),
      ),
    );
    await DownloadedEmbeddedCoverResolver.scheduleRefreshForPath(
      item.filePath,
      beforeModTime: beforeModTime,
      force: result == true,
      onChanged: _onEmbeddedCoverChanged,
    );
  }
}
