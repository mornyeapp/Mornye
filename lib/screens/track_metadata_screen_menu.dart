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
          onTap: () => _enqueueThis(ref, playNext: true),
        ),
      if (_fileExists && showPlayer)
        _MetadataOption(
          icon: Icons.queue_music,
          label: l10n.trackAddToQueue,
          group: _MenuGroup.play,
          onTap: () => _enqueueThis(ref, playNext: false),
        ),
      if (desktopSongs.isNotEmpty)
        _MetadataOption(
          icon: Icons.phone_android,
          label: l10n.linkSaveToPhone,
          group: _MenuGroup.send,
          onTap: () => linkSaveSongsToPhone(screenContext, ref, desktopSongs),
        ),
      if (phoneSongs.isNotEmpty && linkClient != null)
        _MetadataOption(
          icon: linkSendToHostIcon(linkClient),
          label: l10n.linkSendToDesktop(linkDesktopName(linkClient)),
          group: _MenuGroup.send,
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
            onTap: send,
          ),
      if (deviceTransferAction(screenContext, uploadItems) case final transfer?)
        _MetadataOption(
          icon: transfer.icon,
          label: transfer.label,
          group: _MenuGroup.send,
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
          onTap: () => uploadToNetworkStorage(screenContext, ref, uploadItems),
        ),
      if (albumName.trim().isNotEmpty)
        _MetadataOption(
          icon: Icons.album_outlined,
          label: l10n.homeGoToAlbum,
          group: _MenuGroup.go,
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
        onTap: () =>
            navigateToArtistCredits(screenContext, artistNames: artistName),
      ),
      _MetadataOption(
        icon: Icons.copy_outlined,
        label: l10n.trackCopyFilePath,
        dividerAbove: _fileExists,
        group: _MenuGroup.copy,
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
        onTap: () =>
            _copyToClipboard(screenContext, '$trackName - $artistName'),
      ),
      if (_canEditMetadataFile)
        _MetadataOption(
          icon: Icons.edit_outlined,
          label: l10n.trackEditMetadata,
          group: _MenuGroup.tags,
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
          onTap: _saveCoverArt,
        ),
      if (remoteFile)
        remote(LinkLibraryAction.saveLyrics)
      else if (_canSaveSidecarFiles)
        _MetadataOption(
          icon: Icons.lyrics_outlined,
          label: l10n.trackSaveLyrics,
          group: _MenuGroup.files,
          onTap: _saveLyrics,
        ),
      if (canEditFile)
        _MetadataOption(
          icon: Icons.travel_explore,
          label: l10n.trackReEnrich,
          group: _MenuGroup.tags,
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
          onTap: _undoReEnrich,
        ),
      if (canRedownload)
        _MetadataOption(
          icon: Icons.download_outlined,
          label: l10n.trackRedownload,
          group: _MenuGroup.files,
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
          onTap: () => _showConvertSheet(screenContext),
        )
      else if (remoteFile)
        remote(LinkLibraryAction.convert),
      if (canEditFile && !_isCueFile)
        _MetadataOption(
          icon: Icons.graphic_eq,
          label: l10n.trackReplayGain,
          group: _MenuGroup.tags,
          onTap: () => _updateReplayGain(),
        )
      else if (remoteFile)
        remote(LinkLibraryAction.replayGain),
      if (canEditFile && !_isCueFile)
        _MetadataOption(
          icon: Icons.remove_circle_outline,
          label: l10n.trackRemoveReplayGain,
          group: _MenuGroup.tags,
          onTap: () => _removeReplayGain(),
        )
      else if (remoteFile)
        remote(LinkLibraryAction.removeReplayGain),
      if (canEditFile && _isCueFile)
        _MetadataOption(
          icon: Icons.call_split,
          label: l10n.cueSplitTitle,
          group: _MenuGroup.files,
          onTap: () => _showCueSplitSheet(screenContext),
        ),
      if (_spotifyId != null || (isrc?.isNotEmpty ?? false))
        _MetadataOption(
          icon: Icons.open_in_new,
          label: l10n.trackOpenOn,
          dividerAbove: true,
          group: _MenuGroup.share,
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
          onTap: () => _shareFile(screenContext),
        ),
      if (downloadItem?.originFilePath != null)
        _MetadataOption(
          icon: Icons.cloud_off_outlined,
          label: l10n.offlineDeleteServer,
          destructive: true,
          group: _MenuGroup.remove,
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

      // A phone groups the rows by kind, as the song menu does; elsewhere
      // they are one connected group.
      final phone = materialPhoneLayout(sheetContext);
      final rows = phone
          ? _phoneMenuGroups(sheetContext, screenContext, options)
          : [
              SettingsGroup(
                connected: true,
                children: [
                  for (final option in options)
                    SettingsItem(
                      icon: option.icon,
                      iconColor: option.destructive ? colorScheme.error : null,
                      title: option.label,
                      titleColor: option.destructive ? colorScheme.error : null,
                      onTap: () =>
                          _closeOptionsMenuAndRun(sheetContext, option.onTap),
                    ),
                ],
              ),
            ];
      // The song stays in place above the rows.
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppSheetHandle(),
            Padding(
              padding: EdgeInsets.fromLTRB(
                connectedRunTitleInset,
                phone ? 8 : 12,
                connectedRunTitleInset,
                phone ? 12 : 8,
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(phone ? 10 : 8),
                    child: _buildOptionsHeaderCover(
                      colorScheme,
                      size: phone ? 52 : 56,
                    ),
                  ),
                  SizedBox(width: phone ? 14 : 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trackName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(sheetContext).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: phone
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (index, group) in rows.indexed) ...[
                      if (index > 0)
                        SizedBox(height: sheetContext.tokens.gapSm),
                      group,
                    ],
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

  /// A phone's More rows as connected groups by kind. Rows act at once and
  /// carry no arrow; the copy items share one Copy row that opens them.
  List<Widget> _phoneMenuGroups(
    BuildContext sheetContext,
    BuildContext screenContext,
    List<_MetadataOption> options,
  ) {
    final colorScheme = Theme.of(sheetContext).colorScheme;
    final byGroup = <_MenuGroup, List<_MetadataOption>>{};
    for (final option in options) {
      byGroup.putIfAbsent(option.group, () => []).add(option);
    }
    return [
      for (final group in _MenuGroup.values)
        if (byGroup[group] case final members?)
          SettingsGroup(
            connected: true,
            children: group == _MenuGroup.copy
                ? [
                    SettingsItem(
                      key: const ValueKey('metadata-menu-copy'),
                      icon: Icons.content_copy_rounded,
                      title: sheetContext.l10n.trackOptionCopy,
                      onTap: () => _showCopyChoices(sheetContext, members),
                    ),
                  ]
                : [
                    for (final option in members)
                      SettingsItem(
                        icon: option.icon,
                        iconColor: option.destructive
                            ? colorScheme.error
                            : null,
                        title: option.label,
                        titleColor: option.destructive
                            ? colorScheme.error
                            : null,
                        showChevron: false,
                        onTap: () =>
                            _closeOptionsMenuAndRun(sheetContext, option.onTap),
                      ),
                  ],
          ),
    ];
  }

  /// The copy choices in a sheet over the menu: the song's names first,
  /// then [members]. A choice closes both sheets and copies.
  Future<void> _showCopyChoices(
    BuildContext sheetContext,
    List<_MetadataOption> members,
  ) async {
    final l10n = sheetContext.l10n;
    final album = albumName.trim();
    void copy(String text) => _copyToClipboard(context, text);
    final choices = <(IconData, String, VoidCallback)>[
      (
        Icons.title_rounded,
        l10n.trackOptionCopyTrackName,
        () => copy(trackName),
      ),
      (
        Icons.person_outline_rounded,
        l10n.trackOptionCopyArtist,
        () => copy(artistName),
      ),
      if (album.isNotEmpty)
        (Icons.album_outlined, l10n.trackOptionCopyAlbum, () => copy(album)),
      // The file's path after the song's names, as the song menu orders them.
      for (final pathLast in [false, true])
        for (final option in members)
          if ((option.label == l10n.trackCopyFilePath) == pathLast)
            (option.icon, option.label, option.onTap),
    ];
    final picked = await showAppBottomSheet<VoidCallback>(
      context: sheetContext,
      useRootNavigator: true,
      title: l10n.trackOptionCopy,
      subtitle: trackName,
      builder: (choiceContext) => SingleChildScrollView(
        padding: EdgeInsets.only(bottom: choiceContext.tokens.gapLg),
        child: AppSheetOptions(
          children: [
            for (final (icon, label, action) in choices)
              AppSheetOption(
                leading: AppIcon(icon),
                title: Text(label),
                onTap: () => Navigator.pop(choiceContext, action),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !sheetContext.mounted) return;
    _closeOptionsMenuAndRun(sheetContext, picked);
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
