// ignore_for_file: invalid_use_of_protected_member
part of 'home_tab.dart';

enum _RecentLayout { card, connected, row }

extension _HomeTabRecentUI on _HomeTabState {
  /// The Mornye desktop Search page lays recents out as a horizontal card shelf.
  bool get _recentAccessAsCards =>
      context.isMornye &&
      isDesktopPlatform &&
      widget.mode == HomeTabMode.search;

  Widget _buildRecentAccess(_RecentAccessView view, ColorScheme colorScheme) {
    final items = view.uniqueItems;
    final layout = _recentAccessAsCards
        ? _RecentLayout.card
        : _plainSearchRows(context)
        ? _RecentLayout.connected
        : _RecentLayout.row;
    final plain = layout == _RecentLayout.connected;
    final runs = isDesktopPlatform && plain;

    // A dismissed row of the one list closes up where it stood.
    final slots = _leavingRecents.slots([
      for (final item in items) item.recentKey,
    ], animate: plain && !runs && items.isNotEmpty && moveListRows(context));

    Widget entry(int index, [int columns = 1, int? slot]) {
      final item = items[index];
      final key = item.recentKey;
      final row = _buildRecentAccessItem(
        item,
        colorScheme,
        view.downloadFilePathByRecentKey[key],
        layout,
      );
      return KeyedSubtree(
        key: ValueKey(key),
        child: plain
            ? ConnectedGroupRow(
                index: slot ?? index ~/ columns,
                count: slot != null
                    ? slots.length
                    : (items.length - index % columns + columns - 1) ~/ columns,
                pressable: true,
                side: runs ? 8 : 16,
                child: row,
              )
            : row,
      );
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: _buildRecentAccessHeader(view, colorScheme, layout),
        ),
        if (items.isNotEmpty && layout == _RecentLayout.card)
          _buildSearchDesktopTileShelf(
            items.length,
            key: const ValueKey('recent-access-cards'),
            (context, index) => entry(index),
          )
        else if (items.isNotEmpty && runs)
          SliverPadding(
            padding:
                const EdgeInsets.fromLTRB(8, 0, 8, 8) +
                EdgeInsets.symmetric(horizontal: homeContentInset(context)),
            sliver: SliverLayoutInfoBuilder<int>(
              select: (constraints) =>
                  _recentColumns(constraints.crossAxisExtent),
              builder: (context, columns) =>
                  _recentRuns(items.length, entry, columns),
            ),
          )
        else if (items.isNotEmpty)
          SliverPadding(
            // Material rows are one connected run that sets its edges.
            padding:
                (plain
                    ? const EdgeInsets.only(bottom: 8)
                    : const EdgeInsets.fromLTRB(16, 0, 16, 8)) +
                EdgeInsets.symmetric(horizontal: homeContentInset(context)),
            sliver: SliverList.builder(
              itemCount: slots.length,
              findChildIndexCallback: (key) =>
                  _leavingRecents.slotOf(slots, key),
              itemBuilder: (context, slot) {
                final key = slots[slot];
                final index = _leavingRecents.liveIndex(slot);
                return index == null
                    ? LeavingRow.gone(
                        _leavingRecents,
                        key,
                        onGone: () => setState(() => _leavingRecents.gone(key)),
                      )
                    : LeavingRow.live(
                        _leavingRecents,
                        key,
                        entry(index, 1, slot),
                        slot: slot,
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
    int count,
    Widget Function(int index, int columns) entry,
    int columns,
  ) {
    final lines = (count + columns - 1) ~/ columns;
    return SliverList.builder(
      itemCount: lines,
      itemBuilder: (context, line) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (
            var index = line * columns;
            index < (line + 1) * columns;
            index++
          )
            Expanded(
              child: index < count
                  ? entry(index, columns)
                  : const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }

  Widget _buildRecentAccessHeader(
    _RecentAccessView view,
    ColorScheme colorScheme,
    _RecentLayout layout,
  ) {
    final uniqueItems = view.uniqueItems;
    final hasHiddenDownloads = view.hasHiddenDownloads;

    // The desktop page: a 15 pt heading with Clear All as small accent text,
    // and a gray line while there is nothing yet.
    if (layout == _RecentLayout.card) {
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
    final phone = layout == _RecentLayout.connected;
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

  void _removeRecentAccessItem(RecentAccessItem item) {
    final notifier = ref.read(recentAccessProvider.notifier);
    if (item.providerId == 'download') {
      notifier.hideDownloadFromRecents(item.id);
    } else {
      notifier.removeItem(item);
    }
  }

  Widget _buildRecentAccessItem(
    RecentAccessItem item,
    ColorScheme colorScheme,
    String? filePath,
    _RecentLayout layout,
  ) {
    final (typeIcon, typeLabel) = _recentAccessType(item);
    final isDownloaded = item.providerId == 'download';
    final (size, radius) = switch (layout) {
      _RecentLayout.card => (_SearchDesktopTile.artworkSize, 0.0),
      _RecentLayout.connected => (_plainRowCover, _plainRowCoverRadius),
      _RecentLayout.row => (context.tokens.coverList, 4.0),
    };
    final artist = item.type == RecentAccessType.artist;
    final cover = DownloadableCover(
      coverUrl: item.imageUrl,
      baseName: item.subtitle == null
          ? item.name
          : '${item.subtitle} - ${item.name}',
      child: _DownloadedOrRemoteCover(
        downloadedFilePath: isDownloaded ? filePath : null,
        imageUrl: item.imageUrl,
        width: size,
        height: size,
        borderRadius: BorderRadius.circular(
          artist && layout != _RecentLayout.card ? size / 2 : radius,
        ),
        fallbackIcon: typeIcon,
        colorScheme: colorScheme,
      ),
    );
    final subtitle = _recentAccessSubtitle(item, typeLabel);
    void open() => _navigateToRecentItem(item, filePath: filePath);

    if (layout == _RecentLayout.card) {
      return _SearchDesktopTile(
        artwork: cover,
        round: artist,
        chevron: item.type != RecentAccessType.track,
        title: item.name,
        subtitle: subtitle,
        onTap: open,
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

    final plain = layout == _RecentLayout.connected;
    final textTheme = Theme.of(context).textTheme;
    final row = InkWell(
      onTap: open,
      borderRadius: plain ? null : BorderRadius.circular(8),
      child: Padding(
        padding: plain
            ? _boxedRowPadding
            : const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          children: [
            cover,
            SizedBox(width: plain ? context.tokens.gapMd : 12),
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
                      color: plain ? colorScheme.onSurface : null,
                    ),
                  ),
                  if (!plain) const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: !plain && isDownloaded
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
    );
    return plain
        ? row
        : Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: row);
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
    final request = ++_recentOpenGeneration;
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
          final artist = item.subtitle ?? '';
          pushPage<void>(
            context,
            (context) => AlbumScreen(
              albumId: item.id,
              albumName: item.name,
              // The page finds it in the songs where it is not known.
              artistName: artist.isEmpty ? null : artist,
              coverUrl: item.imageUrl,
            ),
          );
        }
        return;
      case RecentAccessType.track:
        bool stillRequested() =>
            request == _recentOpenGeneration &&
            TickerMode.getValuesNotifier(context).value.enabled;

        // The file first: songs sent over Link have no source id.
        final history = ref.read(downloadHistoryProvider.notifier);
        final historyItem =
            (filePath == null
                ? null
                : await history.getByFilePathAsync(filePath)) ??
            await history.getBySpotifyIdAsync(item.id);
        if (!mounted || !stillRequested()) return;
        if (historyItem != null) {
          await openDownloadedTrackDetails(
            context,
            historyItem,
            canOpen: stillRequested,
            onCoverChanged: _onEmbeddedCoverChanged,
          );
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
}
