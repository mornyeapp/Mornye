// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
part of 'track_metadata_screen.dart';

extension _TrackMetadataMenu on _TrackMetadataScreenState {
  /// The overflow menu's items in order. Every surface starts a new group
  /// where an item asks for a divider or is destructive.
  List<_MetadataOption> _menuOptions(
    BuildContext screenContext,
    WidgetRef ref,
    ColorScheme colorScheme,
    AppLocalizations l10n,
  ) {
    final canEditFile = _fileExists && !_isNetworkItem;
    final showPlayer = ref.read(playerUiEnabledProvider);
    final localItem = _localLibraryItem;
    final downloadItem = _downloadItem;
    final linkTransfers = linkTransfersAvailable(ref);
    final desktopSongs = localItem == null || !linkTransfers
        ? const <LinkOfflineSong>[]
        : linkDesktopSongsOf(ref, [localItem]);
    final linkClient = ref.read(linkPhoneClientProvider);
    final remoteItem = localItem == null
        ? null
        : UnifiedLibraryItem.fromLocalLibrary(localItem);
    final remoteFile =
        _fileExists &&
        remoteItem != null &&
        linkClient != null &&
        linkClient.server.supports(LinkHostFeatures.libraryJobs) &&
        linkDesktopSongId(remoteItem.filePath, linkClient.server) != null;
    final container = ProviderScope.containerOf(screenContext, listen: false);
    // The computer's copy offers the file actions of a song on this phone,
    // in the same places and words; the dialogs name the computer.
    _MetadataOption remote(LinkLibraryAction action) => _MetadataOption(
      icon: linkLibraryActionIcon(action),
      label: linkLibraryActionLabel(screenContext, action),
      destructive: action == LinkLibraryAction.delete,
      group: switch (action) {
        LinkLibraryAction.delete => _MenuGroup.remove,
        LinkLibraryAction.saveCover ||
        LinkLibraryAction.saveLyrics ||
        LinkLibraryAction.convert => _MenuGroup.files,
        _ => _MenuGroup.tags,
      },
      kind: switch (action) {
        LinkLibraryAction.delete => MenuKind.asks,
        LinkLibraryAction.saveCover => MenuKind.saveCover,
        LinkLibraryAction.saveLyrics => MenuKind.saveLyrics,
        LinkLibraryAction.convert => MenuKind.convert,
        LinkLibraryAction.editMetadata => MenuKind.editDetails,
        LinkLibraryAction.reEnrich => MenuKind.findDetails,
        LinkLibraryAction.removeReplayGain => MenuKind.hostedTool,
        _ => MenuKind.tool,
      },
      onTap: () =>
          runLinkLibraryAction(screenContext, container, [remoteItem!], action),
    );
    final phoneSongs = !linkTransfers || !_fileExists
        ? const <UnifiedLibraryItem>[]
        : linkPhoneSongItemsOf([
            if (localItem != null)
              UnifiedLibraryItem.fromLocalLibrary(localItem)
            else if (downloadItem != null)
              UnifiedLibraryItem.fromDownloadHistory(downloadItem),
          ]);
    final redownloadSource = _redownloadSource;
    // The new file goes to the download folder, so a missing file qualifies.
    final canRedownload =
        _canSaveSidecarFiles &&
        !remoteFile &&
        !LocalTrackRedownloadService.isQueued(
          redownloadSource,
          ref.read(downloadQueueProvider).items,
          sourceTrackId: _spotifyId,
        );
    final uploadItems = [
      if (_fileExists && !_isNetworkItem)
        if (localItem != null)
          UnifiedLibraryItem.fromLocalLibrary(localItem)
        else if (downloadItem != null)
          UnifiedLibraryItem.fromDownloadHistory(downloadItem),
    ];
    return <_MetadataOption>[
      if (canSaveNetworkOfflineSource(cleanFilePath) && desktopSongs.isEmpty)
        _MetadataOption(
          icon: Icons.download_for_offline_outlined,
          label: l10n.offlineSave,
          group: _MenuGroup.play,
          onTap: () => saveNetworkOffline(screenContext, ref, [
            if (localItem != null)
              UnifiedLibraryItem.fromLocalLibrary(localItem)
            else if (downloadItem != null)
              UnifiedLibraryItem.fromDownloadHistory(downloadItem),
          ]),
        ),
      if (_fileExists && showPlayer)
        _MetadataOption(
          icon: Icons.playlist_play,
          label: l10n.trackPlayNext,
          group: _MenuGroup.play,
          kind: MenuKind.playNext,
          onTap: () => _enqueueThis(ref, playNext: true),
        ),
      if (_fileExists && showPlayer)
        _MetadataOption(
          icon: Icons.queue_music,
          label: l10n.trackAddToQueue,
          group: _MenuGroup.play,
          kind: MenuKind.addToQueue,
          onTap: () => _enqueueThis(ref, playNext: false),
        ),
      if (desktopSongs.isNotEmpty)
        _MetadataOption(
          icon: Icons.phone_android,
          label: l10n.linkSaveToPhone,
          group: _MenuGroup.send,
          kind: MenuKind.send,
          onTap: () => linkSaveSongsToPhone(screenContext, ref, desktopSongs),
        ),
      if (phoneSongs.isNotEmpty && linkClient != null)
        _MetadataOption(
          icon: linkSendToHostIcon(linkClient),
          label: l10n.linkSendToDesktop(linkDesktopName(linkClient)),
          group: _MenuGroup.send,
          kind: MenuKind.send,
          onTap: () => linkSendSongsToDesktop(screenContext, ref, phoneSongs),
        ),
      for (final action in desktopLinkTransferActions(
        screenContext,
        ref,
        uploadItems,
      ))
        if (action.onSelected case final send?)
          _MetadataOption(
            icon: action.icon,
            label: action.label,
            group: _MenuGroup.send,
            kind: MenuKind.send,
            onTap: send,
          ),
      if (deviceTransferAction(screenContext, uploadItems) case final transfer?)
        _MetadataOption(
          icon: transfer.icon,
          label: transfer.label,
          group: _MenuGroup.send,
          kind: MenuKind.send,
          onTap: transfer.onSelected!,
        ),
      if (networkUploadOffered(
        ref.read(networkUploadConnectionsProvider).value,
        uploadItems,
      ))
        _MetadataOption(
          icon: Icons.cloud_upload_outlined,
          label: l10n.networkUpload,
          group: _MenuGroup.send,
          kind: MenuKind.send,
          onTap: () => uploadToNetworkStorage(screenContext, ref, uploadItems),
        ),
      if (albumName.trim().isNotEmpty)
        _MetadataOption(
          icon: Icons.album_outlined,
          label: l10n.homeGoToAlbum,
          group: _MenuGroup.go,
          kind: MenuKind.album,
          onTap: () => navigateToAlbum(
            screenContext,
            albumName: albumName,
            artistName: albumArtist ?? artistName,
            coverUrl: _coverUrl,
          ),
        ),
      _MetadataOption(
        icon: Icons.person_outline,
        label: l10n.mornyeGoToArtist,
        group: _MenuGroup.go,
        kind: MenuKind.artist,
        onTap: () =>
            navigateToArtistCredits(screenContext, artistNames: artistName),
      ),
      _MetadataOption(
        icon: Icons.copy_outlined,
        label: l10n.trackCopyFilePath,
        dividerAbove: _fileExists,
        group: _MenuGroup.copy,
        kind: MenuKind.copy,
        onTap: () => _copyToClipboard(screenContext, cleanFilePath),
      ),
      if (_fileExists && canRevealInFileManager(cleanFilePath))
        _MetadataOption(
          icon: revealInFileManagerIcon,
          label: revealInFileManagerLabel(l10n),
          group: _MenuGroup.go,
          onTap: () => revealWithFeedback(screenContext, cleanFilePath),
        ),
      _MetadataOption(
        icon: Icons.copy_all_rounded,
        label: l10n.trackOptionCopyTrackAndArtist,
        group: _MenuGroup.copy,
        kind: MenuKind.copy,
        onTap: () =>
            _copyToClipboard(screenContext, '$trackName - $artistName'),
      ),
      if (_canEditMetadataFile)
        _MetadataOption(
          icon: Icons.edit_outlined,
          label: l10n.trackEditMetadata,
          group: _MenuGroup.tags,
          kind: MenuKind.editDetails,
          onTap: () => _showEditMetadataSheet(screenContext, ref, colorScheme),
        )
      else if (remoteFile)
        remote(LinkLibraryAction.editMetadata),
      if (remoteFile)
        remote(LinkLibraryAction.saveCover)
      else if (_canSaveSidecarFiles &&
          (_coverUrl != null || _fileExists || _hasPath(_localCoverPath)))
        _MetadataOption(
          icon: Icons.image_outlined,
          label: l10n.trackSaveCoverArt,
          group: _MenuGroup.files,
          kind: MenuKind.saveCover,
          onTap: _saveCoverArt,
        ),
      if (remoteFile)
        remote(LinkLibraryAction.saveLyrics)
      else if (_canSaveSidecarFiles)
        _MetadataOption(
          icon: Icons.lyrics_outlined,
          label: l10n.trackSaveLyrics,
          group: _MenuGroup.files,
          kind: MenuKind.saveLyrics,
          onTap: _saveLyrics,
        ),
      if (canEditFile)
        _MetadataOption(
          icon: Icons.travel_explore,
          label: l10n.trackReEnrich,
          group: _MenuGroup.tags,
          kind: MenuKind.findDetails,
          onTap: _reEnrichMetadata,
        )
      else if (remoteFile)
        remote(LinkLibraryAction.reEnrich),
      // Restored through the metadata editor, so network songs that it can
      // write qualify too.
      if (_reEnrichUndoAvailable && _canEditMetadataFile)
        _MetadataOption(
          icon: Icons.undo,
          label: l10n.trackReEnrichUndo,
          group: _MenuGroup.tags,
          kind: MenuKind.tool,
          onTap: _undoReEnrich,
        ),
      if (canRedownload)
        _MetadataOption(
          icon: Icons.download_outlined,
          label: l10n.trackRedownload,
          group: _MenuGroup.files,
          kind: MenuKind.tool,
          onTap: () => redownloadTrack(
            screenContext,
            ref,
            redownloadSource,
            sourceTrackId: _spotifyId,
          ),
        ),
      if (canEditFile && _isConvertibleFormat)
        _MetadataOption(
          icon: Icons.swap_horiz,
          label: l10n.trackConvertFormat,
          group: _MenuGroup.files,
          kind: MenuKind.convert,
          onTap: () => _showConvertSheet(screenContext),
        )
      else if (remoteFile)
        remote(LinkLibraryAction.convert),
      if (canEditFile && !_isCueFile)
        _MetadataOption(
          icon: Icons.graphic_eq,
          label: l10n.trackReplayGain,
          group: _MenuGroup.tags,
          kind: MenuKind.tool,
          onTap: () => _updateReplayGain(),
        )
      else if (remoteFile)
        remote(LinkLibraryAction.replayGain),
      if (canEditFile && !_isCueFile)
        _MetadataOption(
          icon: Icons.remove_circle_outline,
          label: l10n.trackRemoveReplayGain,
          group: _MenuGroup.tags,
          kind: MenuKind.hostedTool,
          onTap: () => _removeReplayGain(),
        )
      else if (remoteFile)
        remote(LinkLibraryAction.removeReplayGain),
      if (canEditFile && _isCueFile)
        _MetadataOption(
          icon: Icons.call_split,
          label: l10n.cueSplitTitle,
          group: _MenuGroup.files,
          kind: MenuKind.tool,
          onTap: () => _showCueSplitSheet(screenContext),
        ),
      if (_spotifyId != null || (isrc?.isNotEmpty ?? false))
        _MetadataOption(
          icon: Icons.open_in_new,
          label: l10n.trackOpenOn,
          dividerAbove: true,
          group: _MenuGroup.share,
          kind: MenuKind.asks,
          onTap: () => OpenOnPlatformSheet.show(
            screenContext,
            spotifyId: _spotifyId ?? '',
            isrc: isrc ?? '',
          ),
        ),
      if (!_isNetworkItem)
        _MetadataOption(
          icon: Icons.share_outlined,
          label: l10n.trackMetadataShare,
          dividerAbove: _spotifyId == null && !(isrc?.isNotEmpty ?? false),
          group: _MenuGroup.share,
          kind: MenuKind.share,
          onTap: () => _shareFile(screenContext),
        ),
      if (downloadItem?.originFilePath != null)
        _MetadataOption(
          icon: Icons.cloud_off_outlined,
          label: l10n.offlineDeleteServer,
          destructive: true,
          group: _MenuGroup.remove,
          kind: MenuKind.asks,
          onTap: () => deleteOfflineServerCopies(screenContext, ref, [
            UnifiedLibraryItem.fromDownloadHistory(downloadItem!),
          ]),
        ),
      if (remoteFile)
        remote(LinkLibraryAction.delete)
      else if (_canDeleteFile)
        _MetadataOption(
          icon: Icons.delete_outline,
          label: downloadItem?.originFilePath != null
              ? l10n.offlineRemove
              : _isNetworkItem
              ? l10n.trackMetadataDelete
              : l10n.trackRemoveFromDevice,
          destructive: true,
          group: _MenuGroup.remove,
          kind: MenuKind.asks,
          onTap: () => _confirmDelete(screenContext, ref, colorScheme),
        ),
    ];
  }

  void _showOptionsMenu(
    BuildContext screenContext,
    WidgetRef ref,
    ColorScheme colorScheme, {
    Rect? anchor,
  }) {
    if (isDesktopPlatform && !screenContext.isMornye) {
      _showDesktopOptionsMenu(screenContext, ref, colorScheme, anchor: anchor);
      return;
    }
    if (materialPhoneLayout(screenContext)) {
      _showPhoneOptionsMenu(screenContext, ref, colorScheme);
      return;
    }
    Widget buildMenu(
      BuildContext sheetContext, [
      ScrollController? controller,
    ]) {
      final l10n = sheetContext.l10n;
      final options = _menuOptions(screenContext, ref, colorScheme, l10n);

      if (sheetContext.isMornye) {
        final groups = <List<MornyeMenuAction>>[];
        for (final option in options) {
          if (option.icon == Icons.share_outlined) {
            continue;
          }
          if (groups.isEmpty || option.dividerAbove || option.destructive) {
            groups.add([]);
          }
          groups.last.add(
            MornyeMenuAction(
              icon: mornyeIconFor(option.icon),
              label: option.label,
              destructive: option.destructive,
              onPressed: () =>
                  _closeOptionsMenuAndRun(sheetContext, option.onTap),
            ),
          );
        }
        return MornyeContextMenu(
          quickActions: [
            if (_fileExists) ...[
              MornyeMenuAction(
                icon: CupertinoIcons.play_fill,
                label: l10n.trackMetadataPlay,
                onPressed: () => _closeOptionsMenuAndRun(
                  sheetContext,
                  () => _openFile(screenContext, rawFilePath),
                ),
              ),
            ],
            if (!_isNetworkItem)
              MornyeMenuAction(
                icon: CupertinoIcons.share_solid,
                label: l10n.trackMetadataShare,
                onPressed: () => _closeOptionsMenuAndRun(
                  sheetContext,
                  () => _shareFile(screenContext),
                ),
              ),
          ],
          groups: groups,
        );
      }

      // The song stays in place above the rows.
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppSheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                connectedRunTitleInset,
                12,
                connectedRunTitleInset,
                8,
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _buildOptionsHeaderCover(colorScheme),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trackName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(sheetContext).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          artistName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(sheetContext).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                controller: controller,
                padding: EdgeInsets.only(bottom: sheetContext.tokens.gapLg),
                child: SettingsGroup(
                  connected: true,
                  children: [
                    for (final option in options)
                      SettingsItem(
                        icon: option.icon,
                        iconColor: option.destructive
                            ? colorScheme.error
                            : null,
                        title: option.label,
                        titleColor: option.destructive
                            ? colorScheme.error
                            : null,
                        onTap: () =>
                            _closeOptionsMenuAndRun(sheetContext, option.onTap),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (screenContext.isMornye) {
      showMornyeContextMenu<void>(
        context: screenContext,
        anchor: anchor,
        // The header's More button is a round glass button of its own.
        roundControl: anchor != null,
        builder: buildMenu,
      );
      return;
    }
    showAppModalBottomSheet<void>(
      context: screenContext,
      useRootNavigator: true,
      isScrollControlled: true,
      // The sheet owns the scrolling, so a pull down at the top closes it.
      builder: (_) => AppScrollableSheet(builder: buildMenu),
    );
  }

  /// Material desktop opens the items as a menu anchored under the More
  /// button, like the Library's right-click menus, instead of a phone sheet.
  void _showDesktopOptionsMenu(
    BuildContext screenContext,
    WidgetRef ref,
    ColorScheme colorScheme, {
    Rect? anchor,
  }) {
    showContextMenu(
      screenContext,
      position:
          anchor?.bottomLeft ??
          contextMenuOriginOf(screenContext) ??
          MediaQuery.sizeOf(screenContext).center(Offset.zero),
      groups: _desktopMenuGroups(screenContext, ref, colorScheme),
    );
  }

  /// The More items as desktop menu groups, a group per divider.
  List<List<ContextMenuAction>> _desktopMenuGroups(
    BuildContext screenContext,
    WidgetRef ref,
    ColorScheme colorScheme,
  ) {
    final options = _menuOptions(
      screenContext,
      ref,
      colorScheme,
      screenContext.l10n,
    );
    final groups = <List<ContextMenuAction>>[];
    for (final option in options) {
      if (groups.isEmpty || option.dividerAbove || option.destructive) {
        groups.add([]);
      }
      groups.last.add(
        ContextMenuAction(
          icon: option.icon,
          label: option.label,
          destructive: option.destructive,
          onSelected: option.onTap,
        ),
      );
    }
    return groups;
  }

  /// The song as Re-download searches for it, with the tags the page read.
  LocalLibraryItem get _redownloadSource => LocalLibraryItem(
    id: _itemId,
    trackName: trackName,
    artistName: artistName,
    albumName: albumName,
    albumArtist: albumArtist,
    filePath: cleanFilePath,
    scannedAt: _addedAt,
    isrc: isrc,
    trackNumber: trackNumber,
    discNumber: discNumber,
    duration: duration,
    releaseDate: releaseDate,
    format: _storedAudioFormat,
  );

  /// A phone's menu: each item in the place of its kind. The ways to copy
  /// start with the song's names and end with the file's path.
  void _showPhoneOptionsMenu(
    BuildContext screenContext,
    WidgetRef ref,
    ColorScheme colorScheme,
  ) {
    final l10n = screenContext.l10n;
    final options = _menuOptions(screenContext, ref, colorScheme, l10n);
    final album = albumName.trim();
    ContextMenuAction copy(IconData icon, String label, String text) =>
        ContextMenuAction(
          icon: icon,
          label: label,
          kind: MenuKind.copy,
          onSelected: () => _copyToClipboard(context, text),
        );
    ContextMenuAction row(_MetadataOption option) {
      final name = switch (option.kind) {
        MenuKind.album => (album, l10n.trackAlbum),
        MenuKind.artist when artistName.trim().isNotEmpty => (
          artistName,
          l10n.trackArtist,
        ),
        _ => null,
      };
      return ContextMenuAction(
        icon: option.icon,
        label: option.label,
        kind: option.kind,
        short: name?.$1,
        value: name?.$2,
        destructive: option.destructive,
        onSelected: option.onTap,
      );
    }

    List<_MetadataOption> of(_MenuGroup group) => [
      for (final option in options)
        if (option.group == group) option,
    ];
    unawaited(
      showContextMenu(
        screenContext,
        position: Offset.zero,
        subject: MenuSubject(
          title: trackName,
          subtitle: artistName,
          art: _coverUrl ?? _localCoverPath,
          songFile: _fileExists && !_isNetworkItem ? cleanFilePath : null,
          icon: Icons.music_note,
        ),
        groups: [
          if (_fileExists)
            [
              ContextMenuAction(
                icon: Icons.play_arrow_rounded,
                label: l10n.trackMetadataPlay,
                kind: MenuKind.play,
                onSelected: () => _openFile(screenContext, rawFilePath),
              ),
            ],
          for (final group in _MenuGroup.values)
            [
              if (group == _MenuGroup.copy) ...[
                copy(
                  Icons.title_rounded,
                  l10n.trackOptionCopyTrackName,
                  trackName,
                ),
                copy(
                  Icons.person_outline_rounded,
                  l10n.trackOptionCopyArtist,
                  artistName,
                ),
                if (album.isNotEmpty)
                  copy(Icons.album_outlined, l10n.trackOptionCopyAlbum, album),
                for (final option in of(group).reversed) row(option),
              ] else
                for (final option in of(group)) row(option),
            ],
        ],
      ),
    );
  }

  Widget _buildOptionsHeaderCover(ColorScheme colorScheme, {double size = 56}) {
    final cacheWidth = (size * 2).round();

    Widget placeholder() => Container(
      width: size,
      height: size,
      color: colorScheme.surfaceContainerHighest,
      child: Icon(Icons.music_note, color: colorScheme.onSurfaceVariant),
    );

    if (_coverUrl != null) {
      return CachedCoverImage(
        imageUrl: _coverUrl!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        memCacheWidth: cacheWidth,
        memCacheHeight: cacheWidth,
        errorWidget: (_, _, _) => placeholder(),
      );
    }

    if (_localCoverPath != null && _localCoverPath!.isNotEmpty) {
      return Image.file(
        File(_localCoverPath!),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        errorBuilder: (_, _, _) => placeholder(),
      );
    }

    return placeholder();
  }
}
