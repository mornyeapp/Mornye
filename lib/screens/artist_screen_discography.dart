// ignore_for_file: invalid_use_of_protected_member
part of 'artist_screen.dart';

extension _ArtistScreenDiscography on _ArtistScreenState {
  void _showDiscographyOptions(
    BuildContext context,
    ColorScheme colorScheme,
    List<ArtistAlbum> albums,
  ) {
    final albumsOnly = albums.where((a) => a.albumType == 'album').toList();
    final singles = albums
        .where((a) => a.albumType == 'single' || a.albumType == 'ep')
        .toList();

    final totalTracks = albums.fold<int>(0, (sum, a) => sum + a.totalTracks);
    final albumTracks = albumsOnly.fold<int>(
      0,
      (sum, a) => sum + a.totalTracks,
    );
    final singleTracks = singles.fold<int>(0, (sum, a) => sum + a.totalTracks);
    final pageContext = context;
    final downloadHost = readLinkDownloadHost(ref);
    // A computer's panel takes the window's theme and the shared title.
    final desktopPanel = context.isMornye && isDesktopPlatform;

    Widget buildSheet(BuildContext context) => AppBottomSheet(
      maxHeightFactor: 0.85,
      title: desktopPanel ? context.l10n.discographyDownload : null,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!desktopPanel)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                child: Row(
                  children: [
                    if (!context.isMornye) ...[
                      Icon(Icons.download, color: colorScheme.primary),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(
                        context.l10n.discographyDownload,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: context.isMornye
                              ? FontWeight.w600
                              : FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            // Material sheets separate the header by space; dividers are Mornye's.
            if (context.isMornye && !desktopPanel) const Divider(height: 1),
            ..._discographyOptions(context, [
              if (albums.isNotEmpty)
                _DiscographyOptionTile(
                  icon: Icons.library_music,
                  title: context.l10n.discographyDownloadAll,
                  subtitle: totalTracks == 0
                      ? null
                      : context.l10n.discographyDownloadAllSubtitle(
                          totalTracks,
                          albums.length,
                        ),
                  onTap: () {
                    Navigator.pop(context);
                    _downloadAlbums(pageContext, albums);
                  },
                ),
              if (downloadHost != null && albums.isNotEmpty)
                _DiscographyOptionTile(
                  key: const ValueKey('link-download-discography-to-host'),
                  icon: Icons.dns_outlined,
                  title: context.l10n.linkDownloadDiscographyOnHost(
                    linkDesktopName(downloadHost),
                  ),
                  subtitle: context.l10n.discographyDownloadAllSubtitle(
                    totalTracks,
                    albums.length,
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    _downloadDiscographyToHost(pageContext, albums);
                  },
                ),
              if (albumsOnly.isNotEmpty)
                _DiscographyOptionTile(
                  icon: Icons.album,
                  title: context.l10n.discographyAlbumsOnly,
                  subtitle: albumTracks == 0
                      ? null
                      : context.l10n.discographyAlbumsOnlySubtitle(
                          albumTracks,
                          albumsOnly.length,
                        ),
                  onTap: () {
                    Navigator.pop(context);
                    _downloadAlbums(pageContext, albumsOnly);
                  },
                ),
              if (singles.isNotEmpty)
                _DiscographyOptionTile(
                  icon: Icons.music_note,
                  title: context.l10n.discographySinglesOnly,
                  subtitle: singleTracks == 0
                      ? null
                      : context.l10n.discographySinglesOnlySubtitle(
                          singleTracks,
                          singles.length,
                        ),
                  onTap: () {
                    Navigator.pop(context);
                    _downloadAlbums(pageContext, singles);
                  },
                ),
              _DiscographyOptionTile(
                icon: Icons.checklist,
                title: context.l10n.discographySelectAlbums,
                subtitle: context.l10n.discographySelectAlbumsSubtitle,
                showDivider: false,
                onTap: () {
                  Navigator.pop(context);
                  enterSelectionMode(albums.first.id);
                },
              ),
            ]),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    showAppModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      // A phone's sheet forces the dark theme on its own glass; a computer's
      // panel keeps the window's theme on the dialog's glass.
      mornyeGlass: desktopPanel,
      builder: (sheetContext) => sheetContext.isMornye && !desktopPanel
          ? Theme(
              data: MornyeTheme.fromContext(
                sheetContext,
                brightness: Brightness.dark,
              ),
              child: MornyeGlassPanel(
                tintOpacity: 0.78,
                refracts: false,
                child: Builder(builder: buildSheet),
              ),
            )
          : buildSheet(sheetContext),
    );
  }

  Future<void> _downloadAlbums(
    BuildContext context,
    List<ArtistAlbum> albums,
  ) async {
    final settings = ref.read(settingsProvider);
    if (settings.askQualityBeforeDownload || settings.allowQualityVariants) {
      DownloadServicePicker.show(
        context,
        recommendedService: _recommendedDownloadService(),
        onSelect: (quality, service) {
          _fetchAndQueueAlbums(albums, service, quality);
        },
        onSelectOnHost: (quality, service) {
          _fetchAndQueueAlbums(albums, service, quality, toHost: true);
        },
      );
    } else {
      // With no service chosen in Settings the first one installed takes
      // the songs, as it does for a single song or album.
      final service = resolveEffectiveDownloadService(
        settings.defaultService,
        ref.read(extensionProvider),
      );
      if (service.isEmpty) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.extensionsNoDownloadProvider),
        );
        return;
      }
      _fetchAndQueueAlbums(albums, service, null);
    }
  }

  /// Queues the whole discography on the host that runs downloads: by the
  /// artist's catalog page when the id names one, else as the songs of
  /// [albums], fetched here.
  Future<void> _downloadDiscographyToHost(
    BuildContext context,
    List<ArtistAlbum> albums,
  ) async {
    final url = serviceArtistUrlFor(widget.artistId);
    if (url != null) {
      await linkDownloadUrlToHost(context, ref, url);
      return;
    }
    await _fetchAndQueueAlbums(
      albums,
      _recommendedDownloadService() ?? '',
      null,
      toHost: true,
    );
  }

  Future<void> _downloadSelectedAlbums(
    BuildContext context,
    List<ArtistAlbum> albums,
  ) async {
    exitSelectionMode();
    await _downloadAlbums(context, albums);
  }

  Future<void> _fetchAndQueueAlbums(
    List<ArtistAlbum> albums,
    String service,
    String? qualityOverride, {
    bool addToPlaylist = false,
    bool toHost = false,
  }) async {
    if (!mounted || _isFetchingDiscography) return;

    final generation = ++_discographyFetchGeneration;
    setState(() => _isFetchingDiscography = true);

    final progressDialogKey = GlobalKey<_FetchingProgressDialogState>();
    unawaited(
      showAppDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => DiscographyFetchingDialog(
          key: progressDialogKey,
          totalAlbums: albums.length,
          onCancel: () {
            _discographyFetchGeneration++;
            setState(() => _isFetchingDiscography = false);
            Navigator.pop(ctx);
          },
        ),
      ).whenComplete(() {
        if (mounted &&
            generation == _discographyFetchGeneration &&
            _isFetchingDiscography) {
          _discographyFetchGeneration++;
          setState(() => _isFetchingDiscography = false);
        }
      }),
    );

    final allTracks = <Track>[];
    int fetchedCount = 0;
    int failedCount = 0;

    for (final album in albums) {
      if (!mounted ||
          generation != _discographyFetchGeneration ||
          !_isFetchingDiscography) {
        break;
      }

      try {
        final tracks = await _fetchAlbumTracks(album);
        if (!mounted || generation != _discographyFetchGeneration) return;
        allTracks.addAll(tracks);
      } catch (e) {
        failedCount++;
      }
      if (!mounted || generation != _discographyFetchGeneration) return;

      fetchedCount++;

      if (mounted) {
        progressDialogKey.currentState?.updateProgress(
          fetchedCount,
          albums.length,
        );
      }
    }

    if (!mounted || generation != _discographyFetchGeneration) return;
    final cancelled = !_isFetchingDiscography;
    setState(() => _isFetchingDiscography = false);
    if (cancelled) return;

    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }

    if (allTracks.isEmpty) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(
            discographyFetchMessage(context.l10n, failedAlbums: failedCount),
          ),
        );
      }
      return;
    }

    if (addToPlaylist) {
      if (failedCount > 0 && mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.discographyFailedToFetch),
        );
      }
      await showAddTracksToPlaylistSheet(context, ref, allTracks);
      return;
    }

    if (toHost) {
      // The host skips what it already has; its own history decides.
      if (failedCount > 0 && mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.discographyFailedToFetch),
        );
      }
      if (!mounted) return;
      await linkDownloadTracksToHost(
        context,
        ref,
        allTracks,
        service: service.isEmpty ? null : service,
        quality: qualityOverride,
      );
      return;
    }

    final settings = ref.read(settingsProvider);
    final skipExisting =
        settings.deduplicateDownloads && !settings.allowQualityVariants;
    final historyLookups = allTracks
        .map((track) => historyLookupForTrack(track, matchAlbum: true))
        .toList(growable: false);
    final existingHistoryKeys = skipExisting
        ? await ref.read(
            downloadHistoryBatchExistsProvider(
              HistoryBatchLookupRequest(historyLookups),
            ).future,
          )
        : const <String>{};
    final tracksToQueue = <Track>[];
    int skippedCount = 0;

    for (var i = 0; i < allTracks.length; i++) {
      final track = allTracks[i];
      final isDownloaded =
          skipExisting &&
          existingHistoryKeys.contains(historyLookups[i].lookupKey);

      if (!isDownloaded) {
        tracksToQueue.add(track);
      } else {
        skippedCount++;
      }
    }

    if (tracksToQueue.isEmpty) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(
            discographyFetchMessage(
              context.l10n,
              failedAlbums: failedCount,
              outcome: context.l10n.snackbarAllAlreadyQueued(skippedCount),
            ),
          ),
        );
      }
      return;
    }

    ref
        .read(downloadQueueProvider.notifier)
        .addMultipleToQueue(
          tracksToQueue,
          service,
          qualityOverride: qualityOverride,
        );

    if (mounted) {
      final message = skippedCount > 0
          ? context.l10n.discographySkippedDownloaded(
              tracksToQueue.length,
              skippedCount,
            )
          : context.l10n.snackbarAddedTracksToQueue(tracksToQueue.length);

      showAppSnackBar(
        context,
        content: Text(
          discographyFetchMessage(
            context.l10n,
            failedAlbums: failedCount,
            outcome: message,
          ),
        ),
        action: buildViewQueueSnackBarAction(context),
      );
    }
  }

  /// Reads [album]'s metadata from the provider it names, if any.
  Future<Map<String, dynamic>> Function()? _albumMetadataLoader(
    ArtistAlbum album,
  ) {
    final providerId = album.providerId;
    if (providerId == null || providerId.isEmpty) return null;
    return () => PlatformBridge.getProviderMetadata(
      providerId,
      'album',
      stripPrefixedResourceId(album.id),
    );
  }

  Future<List<Track>> _fetchAlbumTracks(ArtistAlbum album) async {
    final providerId = album.providerId;
    if (providerId != null && providerId.isNotEmpty) {
      final resourceId = stripPrefixedResourceId(album.id);
      final metadata = await PlatformBridge.getProviderMetadata(
        providerId,
        'album',
        resourceId,
      );
      if (metadata['track_list'] != null) {
        final tracksList = metadata['track_list'] as List<dynamic>;
        return tracksList
            .map((t) => _parseTrack(t as Map<String, dynamic>, album: album))
            .toList();
      }
    } else {
      final url = 'https://open.spotify.com/album/${album.id}';
      final result = await PlatformBridge.handleURLWithExtension(url);
      if (result != null && result['tracks'] != null) {
        final tracksList = result['tracks'] as List<dynamic>;
        return tracksList
            .map((t) => _parseTrack(t as Map<String, dynamic>, album: album))
            .toList();
      }
    }
    return [];
  }
}

/// The message after fetching an artist's albums: [outcome] carries the note
/// that some albums failed, and without songs it says why there are none.
@visibleForTesting
String discographyFetchMessage(
  AppLocalizations l10n, {
  required int failedAlbums,
  String? outcome,
}) {
  if (outcome == null) {
    return failedAlbums > 0
        ? l10n.discographyFetchFailedAll
        : l10n.discographyNoAlbums;
  }
  return failedAlbums > 0
      ? '$outcome\n${l10n.discographyFailedToFetch}'
      : outcome;
}

/// The options as Mornye's plain list, a computer's ruled panel rows, or as
/// one Material connected group.
List<Widget> _discographyOptions(BuildContext context, List<Widget> rows) =>
    context.isMornye
    ? isDesktopPlatform
          ? [AppSheetOptions(children: rows)]
          : rows
    : [SettingsGroup(connected: true, children: rows)];

class _DiscographyOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;

  /// Null when the source lists its albums without a track count.
  final String? subtitle;
  final VoidCallback onTap;
  final bool showDivider;

  const _DiscographyOptionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final subtitle = this.subtitle;
    if (context.isMornye && isDesktopPlatform) {
      // A computer's panel row: gray glyph, title and a gray note.
      return AppSheetOption(
        leading: Icon(icon),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle),
        onTap: onTap,
      );
    }
    if (context.isMornye) {
      final textTheme = Theme.of(context).textTheme;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 16),
              onPressed: onTap,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: textTheme.bodyLarge),
                        if (subtitle != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            style: textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.72,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Icon(
                    mornyeIconFor(icon),
                    size: 22,
                    color: colorScheme.onSurface,
                  ),
                ],
              ),
            ),
            if (showDivider) const Divider(height: 0.5, thickness: 0.5),
          ],
        ),
      );
    }
    // A row of the sheet's connected group, like the other menus.
    return SettingsItem(
      icon: icon,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
    );
  }
}

/// The progress of fetching an artist's albums before they download.
@visibleForTesting
class DiscographyFetchingDialog extends StatefulWidget {
  final int totalAlbums;
  final VoidCallback onCancel;

  const DiscographyFetchingDialog({
    super.key,
    required this.totalAlbums,
    required this.onCancel,
  });

  @override
  State<DiscographyFetchingDialog> createState() =>
      _FetchingProgressDialogState();
}

class _FetchingProgressDialogState extends State<DiscographyFetchingDialog> {
  int _current = 0;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _total = widget.totalAlbums;
  }

  void updateProgress(int current, int total) {
    if (mounted) {
      setState(() {
        _current = current;
        _total = total;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final progress = _total > 0 ? _current / _total : 0.0;

    if (context.isMornye && isDesktopPlatform) {
      // As the batch progress panel: the title, a thin bar and the count in
      // small gray text, with Cancel at the bottom right.
      return AppAlertDialog(
        title: Text(context.l10n.discographyFetchingTracks),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppProgressIndicator.linear(
              value: progress > 0 ? progress : null,
              trackColor: colorScheme.onSurface.withValues(alpha: 0.1),
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              wavy: false,
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.discographyFetchingAlbum(_current, _total),
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        actions: [
          AppDialogAction(
            onPressed: widget.onCancel,
            child: Text(context.l10n.dialogCancel),
          ),
        ],
      );
    }

    if (materialRefreshedLayout(context)) {
      // The app's progress prompt, as a batch download: the badge, the
      // title and one flat bar with the count and percent.
      return AppAlertDialog(
        icon: const AppIcon(Icons.library_music),
        title: Text(context.l10n.discographyFetchingTracks),
        content: Padding(
          padding: EdgeInsets.only(top: context.tokens.gapSm),
          child: PromptProgress(
            value: progress > 0 ? progress : null,
            label: context.l10n.discographyFetchingAlbum(_current, _total),
            semanticsLabel: context.l10n.discographyFetchingTracks,
          ),
        ),
        actions: [
          AppDialogAction(
            onPressed: widget.onCancel,
            child: Text(context.l10n.dialogCancel),
          ),
        ],
      );
    }

    return AppAlertDialog(
      backgroundColor: colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AppProgressIndicator.circular(
                  value: progress > 0 ? progress : null,
                  strokeWidth: 4,
                  trackColor: colorScheme.surfaceContainerHighest,
                ),
                Icon(Icons.library_music, color: colorScheme.primary, size: 24),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            context.l10n.discographyFetchingTracks,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.discographyFetchingAlbum(_current, _total),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: AppProgressIndicator.linear(
              value: progress > 0 ? progress : null,
              trackColor: colorScheme.surfaceContainerHighest,
              minHeight: 6,
            ),
          ),
        ],
      ),
      actions: [
        AppDialogAction(
          onPressed: widget.onCancel,
          child: Text(context.l10n.dialogCancel),
        ),
      ],
    );
  }
}
