part of 'track_metadata_screen.dart';

extension _TrackMetadataFileActions on _TrackMetadataScreenState {
  Future<void> _showEditMetadataSheet(
    BuildContext context,
    WidgetRef ref,
    ColorScheme colorScheme,
  ) async {
    final sourcePath = cleanFilePath;
    var initialValues = const <String, String>{};
    Map<String, String>? savedFields;
    final before = _reEnrichItem();
    final saved = await SheetFlow.run(context, (flow) async {
      Map<String, dynamic>? fileMetadata;
      try {
        final reading = readPlaybackFileMetadataWithRetry(sourcePath);
        final result = flow.hasPages
            ? await flow.wait(
                reading,
                title: context.l10n.trackEditMetadata,
                label: context.l10n.linkFileReading,
              )
            : await reading;
        if (result == null) return null;
        if (result['error'] == null) fileMetadata = result;
      } catch (e) {
        if (sourcePath.startsWith('network://')) {
          if (!context.mounted || sourcePath != cleanFilePath) return null;
          final message = context.friendlyError(e);
          if (flow.isOpen && flow.hasPages) {
            await flow
                .step<bool>(
                  (context) => ReEnrichResultPage(
                    title: context.l10n.trackEditMetadata,
                    message: message,
                  ),
                )
                .ask();
          } else {
            showAppSnackBar(context, content: Text(message));
          }
          return null;
        }
        debugPrint('readFileMetadata failed, using item data: $e');
      }

      if (!mounted || !context.mounted || sourcePath != cleanFilePath) {
        return null;
      }
      initialValues = _metadataEditorValues(fileMetadata);
      final initialDurationSeconds =
          readPositiveInt(fileMetadata?['duration']) ?? duration ?? 0;
      return EditMetadataSheet(
        colorScheme: colorScheme,
        initialValues: initialValues,
        filePath: sourcePath,
        sourceTrackId: _spotifyId,
        durationMs: initialDurationSeconds > 0
            ? initialDurationSeconds * 1000
            : 0,
        // Typed artist names are saved as entered, even in primary mode.
        artistTagMode: artistTagModeForExistingTags(
          ref.read(settingsProvider).artistTagMode,
        ),
        cover: _embeddedCoverForEditor,
        onTagsSaved: (fields) => savedFields = fields,
      ).show(context, flow: flow);
    }, dialogSize: AppDialogSize.wide);

    if (saved == true && mounted && sourcePath == cleanFilePath) {
      showAppSnackBar(
        this.context,
        content: Text(this.context.l10n.snackbarMetadataSaved),
      );
      Map<String, dynamic>? tags;
      try {
        final readback = await readPlaybackFileMetadataWithRetry(sourcePath);
        if (!mounted || sourcePath != cleanFilePath) return;
        final refreshed = savedFields == null
            ? readback
            : partialMetadataReadback(
                readback,
                stored: before.toJson(),
                previousTags: initialValues,
                edits: savedFields!,
              );
        if (refreshed['error'] == null) tags = refreshed;
        final refreshedLyrics = refreshed['lyrics']?.toString().trim() ?? '';
        final refreshedInstrumental = isInstrumentalLyricsMarker(
          refreshedLyrics,
        );
        final refreshedDisplayLyrics = cleanLyricsForDisplay(refreshedLyrics);
        _setState(() {
          _editedMetadata = refreshed;
          _tagsChanged = false;
          _lyricsError = null;
          _isInstrumental = refreshedInstrumental;
          _embeddedLyricsChecked = true;
          if (refreshedDisplayLyrics.isNotEmpty) {
            _lyrics = refreshedDisplayLyrics;
            _rawLyrics = refreshedLyrics;
            _lyricsSource = context.l10n.trackLyricsEmbeddedSource;
            _lyricsEmbedded = true;
          } else if (refreshedInstrumental) {
            _lyrics = null;
            _rawLyrics = null;
            _lyricsSource = context.l10n.trackLyricsEmbeddedSource;
            _lyricsEmbedded = true;
          } else {
            _lyrics = null;
            _rawLyrics = null;
            _lyricsSource = null;
            _lyricsEmbedded = false;
          }
        });
        if (_isNetworkItem) await _syncNetworkLibraryMetadata(refreshed);
      } catch (_) {
        if (mounted && sourcePath == cleanFilePath) _setState(() {});
      }
      if (!mounted || sourcePath != cleanFilePath) return;
      if (!_isNetworkItem) await _refreshEmbeddedCoverPreview(force: true);
      if (!mounted || sourcePath != cleanFilePath) return;
      _markMetadataChanged();
      await _syncDownloadHistoryMetadata(tags: tags, previous: initialValues);
    }
  }

  Map<String, String> _metadataEditorValues(Map<String, dynamic>? metadata) {
    String val(String key, String? fallback) =>
        metadata?[key]?.toString() ?? fallback ?? '';

    return {
      'title': val('title', trackName),
      'artist': val('artist', artistName),
      'album': val('album', albumName),
      'album_artist': val('album_artist', albumArtist),
      'date': val('date', releaseDate),
      'track_number': val('track_number', trackNumber?.toString()),
      'total_tracks': val('total_tracks', totalTracks?.toString()),
      'disc_number': val('disc_number', discNumber?.toString()),
      'total_discs': val('total_discs', totalDiscs?.toString()),
      'genre': val('genre', genre),
      'isrc': val('isrc', isrc),
      'label': val('label', label),
      'copyright': val('copyright', copyright),
      'composer': val('composer', composer),
      'comment': val('comment', null),
      'album_type': val('album_type', albumType),
      'explicit': (parseExplicitFlag(metadata?['explicit']) ?? isExplicit)
          ? '1'
          : '0',
      'upc': val('upc', upc),
      'lyrics': val('lyrics', null),
    };
  }

  Future<void> _syncNetworkLibraryMetadata(
    Map<String, dynamic> metadata,
  ) async {
    final item = _localLibraryItem;
    if (item == null || !_isNetworkItem) return;
    final library = ref.read(localLibraryProvider.notifier);
    final name = Uri.parse(item.filePath).pathSegments.last;
    String? coverPath;
    final cover = metadata['cover_path'];
    if (cover is String && cover.isNotEmpty) {
      try {
        coverPath = await promoteNetworkLibraryCover(
          cover,
          '${(await getApplicationSupportDirectory()).path}/library_covers',
        );
      } catch (error) {
        _log.w('Could not retain the edited network cover: $error');
      }
    }
    final edited = LocalLibraryItem.fromJson({
      ...item.toJson(),
      ...networkLibraryRow(item.filePath, NetworkEntry(name, name), metadata),
      'coverPath': coverPath ?? item.coverPath,
      'scannedAt': item.scannedAt.toIso8601String(),
      'fileModTime': item.fileModTime,
      'networkFileVersion': null,
    });
    final updated = await LibraryDatabase.instance.updateFileTags(
      edited,
      explicit: parseExplicitFlag(metadata['explicit']),
      hasLyrics: edited.hasLyrics,
      coverPath: coverPath,
    );
    if (!updated) return;
    if (mounted && cleanFilePath == item.filePath) {
      _setState(() => _currentLocalLibraryItem = edited);
    }
    await library.refreshEditedTags();
  }

  Future<void> _confirmDelete(
    BuildContext screenContext,
    WidgetRef ref,
    ColorScheme colorScheme,
  ) async {
    if (_isDeleting) return;
    final filePath = cleanFilePath;
    final cueItem = _isCueVirtualTrack ? _localLibraryItem : null;
    final l10n = screenContext.l10n;
    final confirmed = await showAppConfirmDialog(
      screenContext,
      title: l10n.trackDeleteConfirmTitle,
      message: _downloadItem?.originFilePath != null
          ? l10n.offlineRemoveMessage
          : _isNetworkItem
          ? l10n.trackDeleteNetworkConfirmMessage
          : l10n.trackDeleteConfirmMessage,
      confirmLabel: l10n.dialogDelete,
      destructive: true,
      filled: false,
      confirmStyle: TextButton.styleFrom(foregroundColor: colorScheme.error),
    );
    if (!confirmed || !mounted || filePath != cleanFilePath) return;
    _isDeleting = true;
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      if (cueItem != null) {
        await container
            .read(localLibraryProvider.notifier)
            .removeItem(cueItem.id);
      } else {
        if (!await container.read(songLeftoversProvider).delete(filePath)) {
          if (screenContext.mounted) {
            showAppSnackBar(
              screenContext,
              content: Text(screenContext.l10n.snackbarDeleteTracksFailed(1)),
            );
          }
          return;
        }
        await removeDeletedLibraryFileEntries(container, [filePath]);
      }
      if (!mounted || filePath != cleanFilePath) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      final navigator = Navigator.of(context);
      if (navigator.canPop()) navigator.pop(true);
    } finally {
      _isDeleting = false;
    }
  }

  void _closeOptionsMenuAndRun(BuildContext sheetContext, VoidCallback action) {
    Navigator.pop(sheetContext);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      action();
    });
  }

  Future<void> _openFile(BuildContext context, String filePath) async {
    // Only the built-in player plays a CUE track's part of the file.
    if (isCueVirtualPath(filePath) &&
        ref.read(settingsProvider).playerMode != 'internal') {
      _showCueVirtualTrackSnackBar(context);
      return;
    }
    try {
      final playbackCover =
          normalizeOptionalString(_localCoverPath) ??
          normalizeOptionalString(_embeddedCoverPreviewPath) ??
          normalizeOptionalString(_coverUrl) ??
          '';
      final durationSeconds = duration;
      await ref
          .read(playbackProvider.notifier)
          .playLocalPath(
            path: filePath,
            title: trackName,
            artist: artistName,
            album: albumName,
            genre: genre,
            coverUrl: playbackCover,
            duration: durationSeconds != null && durationSeconds > 0
                ? Duration(seconds: durationSeconds)
                : null,
            bitDepth: bitDepth,
            sampleRate: sampleRate,
            bitrate: _audioBitrate,
            format: _storedAudioFormat,
            explicit: isExplicit,
          );
    } catch (e) {
      if (context.mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  void _copyToClipboard(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    showAppSnackBar(
      context,
      content: Text(context.l10n.trackCopiedToClipboard),
      duration: const Duration(seconds: 2),
    );
  }

  Future<void> _shareFile(BuildContext context) async {
    if (_isCueVirtualTrack) {
      _showCueVirtualTrackSnackBar(context);
      return;
    }

    String sharePath = cleanFilePath;
    if (!await fileExists(sharePath)) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.snackbarFileNotFound),
        );
      }
      return;
    }

    final shareTitle = '$trackName - $artistName';

    try {
      // For SAF content URIs, use native share intent directly (zero-copy)
      if (isContentUri(sharePath)) {
        await PlatformBridge.shareContentUri(sharePath, title: shareTitle);
      } else {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(sharePath)], text: shareTitle),
        );
      }
    } catch (error) {
      _log.w('Could not share a track file: $error');
      if (context.mounted) {
        showAppSnackBar(context, content: Text(context.l10n.trackShareFailed));
      }
    }
  }

  String _formatFullDate(BuildContext context, DateTime date) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    return DateFormat.yMMMd(locale).add_Hm().format(date);
  }
}
