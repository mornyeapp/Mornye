import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/controllers/track_history_snapshot.dart';
import 'package:mornye/providers/collection_track_files_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/song_share_sheet.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/collection_header_actions.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/provider_resource_ids.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/motion_header_banner.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/track_list_tile.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/track_list_table.dart';
import 'package:mornye/widgets/track_detail_actions.dart';
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/collection_suggestions_section.dart';
import 'package:mornye/widgets/downloadable_cover.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';

class PlaylistScreen extends ConsumerStatefulWidget implements WideContentPage {
  final String playlistName;
  final String? coverUrl;
  final String? headerVideoUrl;
  final List<Track> tracks;
  final String? playlistId;
  final String? metadataProviderId;
  final String? recommendedService;

  const PlaylistScreen({
    super.key,
    required this.playlistName,
    this.coverUrl,
    this.headerVideoUrl,
    required this.tracks,
    this.playlistId,
    this.metadataProviderId,
    this.recommendedService,
  });

  @override
  ConsumerState<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends ConsumerState<PlaylistScreen>
    with
        SelectionModeMixin<PlaylistScreen>,
        CollapsingHeaderScrollMixin<PlaylistScreen> {
  final _historySnapshot = TrackHistorySnapshot();
  final _backdrop = CollectionBackdrop();

  late final _selection = CatalogTrackSelection(_trackSelectionId);
  ValueChanged<int>? _activateDesktopRow;
  List<Track>? _fetchedTracks;
  bool _isLoading = false;
  String? _error;
  String? _resolvedPlaylistName;
  String? _resolvedCoverUrl;
  String? _resolvedHeaderVideoUrl;

  List<Track> get _tracks => _fetchedTracks ?? widget.tracks;
  String get _playlistName => _resolvedPlaylistName ?? widget.playlistName;
  String? get _coverUrl => _resolvedCoverUrl ?? widget.coverUrl;
  String? get _headerVideoUrl =>
      _resolvedHeaderVideoUrl ?? widget.headerVideoUrl;

  /// Playlists can legitimately contain the same track twice, so selection is
  /// keyed by position as well as id (matching the album screen).
  String _trackSelectionId(Track track, int index) => '${track.id}#$index';

  List<Track> get _selectedTracks => [
    for (var index = 0; index < _tracks.length; index++)
      if (selectedIds.contains(_trackSelectionId(_tracks[index], index)))
        _tracks[index],
  ];

  CollectionSelectionBarBuilder _selectionBarBuilder(
    BuildContext context,
    ColorScheme colorScheme,
    List<String> ids,
  ) {
    final selectedCount = selectedIds.length;
    final transfer = selectedTracksTransferButton(
      context,
      ref,
      _selectedTracks,
      exitSelectionMode,
    );
    final download = SelectionActionButton(
      id: SelectionActionId.download,
      icon: Icons.download_rounded,
      label: '${context.l10n.dialogDownload} ($selectedCount)',
      onPressed: selectedCount == 0 ? null : _downloadSelected,
      colorScheme: colorScheme,
    );
    return (bottomPadding) => buildSelectionBar(
      ids: ids,
      bottomPadding: bottomPadding,
      // A Mornye computer keeps the capsule at its own width.
      children: [
        if (context.isMornye && isDesktopPlatform)
          SelectionActionGrid(children: [?transfer, download])
        else ...[
          if (transfer != null) ...[
            SizedBox(width: double.infinity, child: transfer),
            const SizedBox(height: 8),
          ],
          SizedBox(width: double.infinity, child: download),
        ],
      ],
    );
  }

  Future<void> _downloadSelected() async {
    final selected = _selectedTracks;
    if (selected.isEmpty) return;
    await queueTracksSkippingDownloaded(
      context,
      ref,
      selected,
      artistNameForPicker: _playlistName,
      recommendedService: widget.recommendedService,
      forceQualityPicker: true,
      onQueued: exitSelectionMode,
    );
  }

  String? _metadataProviderId(String playlistId) {
    final providerId = resolvePreferredMetadataProviderId(
      widget.metadataProviderId,
      playlistId,
    );
    if (providerId == null) return null;
    final effective = resolveEffectiveMetadataProvider(
      providerId,
      ref.read(extensionProvider),
    );
    return effective.isEmpty ? null : effective;
  }

  String _metadataResourceId(String providerId, String playlistId) {
    return stripPrefixedResourceId(playlistId);
  }

  String? _recommendedDownloadService() {
    final explicit = widget.recommendedService;
    if (explicit != null && explicit.isNotEmpty) {
      return explicit;
    }

    final playlistId = widget.playlistId;
    if (playlistId != null) {
      final providerId = resolvePreferredMetadataProviderId(
        widget.metadataProviderId,
        playlistId,
      );
      if (providerId != null && providerId.isNotEmpty) {
        return providerId;
      }
    }

    final source = _tracks.firstOrNull?.source;
    if (source != null && source.isNotEmpty) {
      return source;
    }

    final trackId = _tracks.firstOrNull?.id ?? '';
    return legacyProviderIdFromResourceId(trackId);
  }

  @override
  void initState() {
    super.initState();
    _fetchTracksIfNeeded();
  }

  Future<void> _fetchTracksIfNeeded() async {
    if (widget.tracks.isNotEmpty || widget.playlistId == null) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      String playlistId = widget.playlistId!;
      late final Map<String, dynamic> result;
      final providerId = _metadataProviderId(playlistId);
      if (providerId != null) {
        result = await PlatformBridge.getProviderMetadata(
          providerId,
          'playlist',
          _metadataResourceId(providerId, playlistId),
        );
      } else {
        result = await PlatformBridge.getProviderMetadata(
          'deezer',
          'playlist',
          playlistId,
        );
      }
      if (!mounted) return;

      final playlistInfo = result['playlist_info'] as Map<String, dynamic>?;
      final owner = playlistInfo?['owner'] as Map<String, dynamic>?;
      final resolvedPlaylistName =
          (playlistInfo?['name'] ?? owner?['name'])?.toString() ??
          _playlistName;

      final trackList = result['track_list'] as List<dynamic>? ?? [];
      final tracks = trackList
          .map(
            (t) => Track.fromBackendMap(
              t as Map<String, dynamic>,
              playlistName: resolvedPlaylistName,
            ),
          )
          .toList();

      final headerVideo = playlistInfo?['header_video']?.toString();

      setState(() {
        // Like an online album: an empty list gets the card with Retry.
        if (tracks.isEmpty) _error = context.l10n.errorNoTracksFound;
        _fetchedTracks = tracks;
        _resolvedPlaylistName = resolvedPlaylistName;
        _resolvedCoverUrl = (playlistInfo?['images'] ?? owner?['images'])
            ?.toString();
        _resolvedHeaderVideoUrl =
            (headerVideo != null && headerVideo.isNotEmpty)
            ? headerVideo
            : _resolvedHeaderVideoUrl;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = context.friendlyError(e);
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) {
      return MornyeArtistSurface(
        imageSource: _coverUrl,
        neutralActions: true,
        child: Builder(builder: _buildPage),
      );
    }
    return _buildPage(context);
  }

  Widget _buildPage(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    _selection.update(_tracks);
    final ids = _selection.ids;
    slideSelectIds = ids;
    pruneSelection(_selection.validIds);
    _activateDesktopRow = null;

    return DesktopListScope(
      onSelectAll: ids.isEmpty ? null : () => selectAll(ids),
      onClearSelection: isSelectionMode ? exitSelectionMode : null,
      onActivate: () {
        final anchor = selectionAnchorId;
        if (anchor == null) return;
        final index = ids.indexOf(anchor);
        if (index >= 0) _activateDesktopRow?.call(index);
      },
      child: CollectionScaffold(
        scrollController: scrollController,
        isSelectionMode: isSelectionMode,
        onExitSelectionMode: exitSelectionMode,
        selectionBarBuilder: isSelectionMode
            ? _selectionBarBuilder(context, colorScheme, ids)
            : null,
        appBar: _buildAppBar(context, colorScheme),
        slivers: [
          // The desktop table fades in once over its skeleton's place;
          // phone rows stagger in on their own.
          LoadedSliverFadeIn(
            loading: _isLoading,
            enabled: isDesktopPlatform,
            sliver: _buildTrackList(context, colorScheme),
          ),
          if (!_isLoading && _tracks.isNotEmpty)
            CollectionEndSliver(
              key: ValueKey((
                widget.metadataProviderId,
                widget.playlistId ?? widget.playlistName,
              )),
              builder: (context) => [
                _buildPlaylistFooter(context, colorScheme),
                if (!isSelectionMode)
                  CollectionSuggestionsSliver(
                    collectionKey:
                        'playlist:${widget.metadataProviderId}:'
                        '${widget.playlistId ?? widget.playlistName}',
                    tracks: _tracks,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildAppBar(BuildContext context, ColorScheme colorScheme) {
    final expandedHeight = calculateExpandedHeight(context);
    final cacheWidth = detailHeaderCoverCacheWidth(context);
    final motionUrl = _headerVideoUrl;
    final hasMotion =
        motionUrl != null &&
        motionUrl.trim().isNotEmpty &&
        Uri.tryParse(motionUrl)?.hasAuthority == true;
    final bgCacheWidth = !context.isMornye && !hasMotion
        ? metadataBackdropCacheExtent(context)
        : cacheWidth;
    // A Mornye computer sets this header as the album pages': the style's
    // own glyph on an empty cover, a plain song count, and Download as the
    // one bright capsule.
    final plain = isDesktopPlatform && context.isMornye;
    Widget playlistPlaceholder({double? size}) {
      return Container(
        color: colorScheme.surfaceContainerHighest,
        child: Icon(
          plain
              ? mornyeIconFor(Icons.queue_music_rounded)
              : Icons.playlist_play,
          size: size ?? 80,
          color: colorScheme.onSurfaceVariant,
        ),
      );
    }

    Widget buildCover() => _coverUrl != null
        ? CachedCoverImage(
            imageUrl: highResCoverUrl(_coverUrl) ?? _coverUrl!,
            fit: BoxFit.cover,
            memCacheWidth: bgCacheWidth,
            placeholder: (_, _) => Container(color: colorScheme.surface),
            errorWidget: (_, _, _) => Container(color: colorScheme.surface),
          )
        : playlistPlaceholder();
    final coverImage = _backdrop.resolve(context, (
      _coverUrl,
      bgCacheWidth,
      colorScheme,
      plain,
    ), buildCover);

    return AlbumDetailHeader(
      title: _playlistName,
      immersive: context.isMornye,
      squareArtwork: !hasMotion,
      expandedHeight: expandedHeight,
      showTitleInAppBar: false,
      showTitleListenable: showTitleNotifier,
      background: hasMotion
          ? MotionHeaderBanner(videoUrl: motionUrl, fallback: coverImage)
          // A Mornye phone shows the cover across the top instead.
          : context.isMornye && !isDesktopPlatform
          ? CoverViewerTap(
              cover: highResCoverUrl(_coverUrl) ?? _coverUrl,
              title: _playlistName,
              child: coverImage,
            )
          : coverImage,
      paletteSource: _coverUrl,
      blurAndScrimBackground: !hasMotion && _coverUrl != null,
      coverBuilder: hasMotion
          ? null
          : (context, coverSize) => _coverUrl != null
                ? CoverViewerTap(
                    cover: highResCoverUrl(_coverUrl) ?? _coverUrl,
                    title: _playlistName,
                    child: DownloadableCover(
                      coverUrl: highResCoverUrl(_coverUrl) ?? _coverUrl,
                      baseName: _playlistName,
                      child: CachedCoverImage(
                        imageUrl: highResCoverUrl(_coverUrl) ?? _coverUrl!,
                        fit: BoxFit.cover,
                        memCacheWidth: cacheWidth,
                        placeholder: (_, _) => playlistPlaceholder(),
                        errorWidget: (_, _, _) => playlistPlaceholder(size: 48),
                      ),
                    ),
                  )
                : playlistPlaceholder(size: 48),
      meta: HeaderMetaRow(
        items: [
          // No "0 tracks" while the songs load or after they failed to.
          if (!_isLoading && _error == null)
            HeaderMetaItem(
              context.l10n.tracksCount(_tracks.length),
              icon: plain ? null : Icons.playlist_play,
            ),
        ],
      ),
      appBarActions: [
        if (isDesktopPlatform)
          HeaderToolbarActions(
            actions: (context, ref) => [
              ?_transferPlaylist(),
              ?linkDownloadOnDesktopAction(
                context,
                ref,
                _tracks,
                service: _recommendedDownloadService(),
                playlistName: _playlistName,
              ),
            ],
          )
        else
          // Share stays a button; the playlist's other actions share More.
          Consumer(
            builder: (toolbar, ref, _) {
              final onDesktop = linkDownloadOnDesktopAction(
                toolbar,
                ref,
                _tracks,
                service: _recommendedDownloadService(),
                playlistName: _playlistName,
              );
              return HeaderShareMore(
                onShare: _tracks.isEmpty ? null : () => _sharePlaylist(toolbar),
                onMore: (button) =>
                    _showPlaylistMenu(button, onDesktop: onDesktop),
              );
            },
          ),
      ],
      actions: CollectionHeaderActions(
        tracks: _tracks,
        onLoveAll: () => loveAllTracks(this.context, ref, _tracks),
        downloadIcon: Icons.download_rounded,
        tonalDownload: !plain,
        onDownloadAll: () => confirmDownloadAllDialog(
          context,
          _tracks.length,
          () => _downloadAll(context),
        ),
        addToPlaylistIcon: plain ? Icons.add : Icons.playlist_add,
        onAddToPlaylist: () => showAddTracksToPlaylistSheet(
          context,
          ref,
          _tracks,
          playlistNamePrefill: widget.playlistName,
          preserveOccurrences: true,
        ),
      ),
    );
  }

  ContextMenuAction?
  _transferPlaylist() => collectionDeviceTransferAction(context, ref, _tracks, (
    title: _playlistName,
    id: 'catalog-playlist:${widget.metadataProviderId}:${widget.playlistId ?? _playlistName}',
  ));

  void _sharePlaylist(BuildContext button) =>
      sharePlaylist(button, name: _playlistName, tracks: _tracks);

  /// The More menu of a phone header: shortcuts for the playlist's main
  /// actions, then the rest. Queue rows show once a song has a file.
  Future<void> _showPlaylistMenu(
    BuildContext button, {
    ContextMenuAction? onDesktop,
  }) async {
    final tracks = _tracks;
    final media = ref.read(playerUiEnabledProvider) && tracks.isNotEmpty
        ? await resolveCollectionTrackFiles(
            ref.read(playbackProvider.notifier),
            tracks,
          ).catchError((Object _) => <PlayableMedia>[])
        : const <PlayableMedia>[];
    if (!mounted || !button.mounted) return;
    final l10n = context.l10n;
    final collections = ref.read(libraryCollectionsProvider);
    final allLoved = tracks.isNotEmpty && tracks.every(collections.isLoved);
    final enabled = tracks.isNotEmpty;
    void enqueue({required bool playNext}) => unawaited(
      ref
          .read(musicPlayerControllerProvider)
          .enqueueMedia(media, playNext: playNext),
    );
    await showHeaderMenu(
      button,
      quickActions: [
        ContextMenuAction(
          icon: Icons.download_rounded,
          label: l10n.dialogDownload,
          onSelected: enabled
              ? () => confirmDownloadAllDialog(
                  context,
                  tracks.length,
                  () => _downloadAll(context),
                )
              : null,
        ),
        ContextMenuAction(
          icon: allLoved ? Icons.favorite : Icons.favorite_border,
          label: allLoved ? l10n.mornyeFavorited : l10n.mornyeFavorite,
          checked: allLoved,
          onSelected: enabled
              ? () => loveAllTracks(context, ref, tracks)
              : null,
        ),
        ContextMenuAction(
          icon: Icons.ios_share,
          label: l10n.trackMetadataShare,
          onSelected: enabled ? () => _sharePlaylist(button) : null,
        ),
      ],
      groups: [
        [
          ContextMenuAction(
            icon: Icons.playlist_add,
            label: l10n.collectionAddToPlaylist,
            onSelected: enabled
                ? () => showAddTracksToPlaylistSheet(
                    context,
                    ref,
                    tracks,
                    playlistNamePrefill: widget.playlistName,
                    preserveOccurrences: true,
                  )
                : null,
          ),
        ],
        if (media.isNotEmpty)
          [
            ContextMenuAction(
              icon: Icons.playlist_play,
              label: l10n.trackPlayNext,
              onSelected: () => enqueue(playNext: true),
            ),
            ContextMenuAction(
              icon: Icons.queue_music,
              label: l10n.trackAddToQueue,
              onSelected: () => enqueue(playNext: false),
            ),
          ],
        [?onDesktop, ?_transferPlaylist()],
      ],
    );
  }

  Widget _buildPlaylistFooter(BuildContext context, ColorScheme colorScheme) =>
      buildTrackListFooter(
        context,
        colorScheme,
        _tracks,
        excludeEpochReleaseDate: true,
      );

  Widget _buildTrackList(BuildContext context, ColorScheme colorScheme) {
    if (_isLoading) {
      // The skeleton rows carry the list's own inset.
      return const SliverToBoxAdapter(child: TrackListSkeleton(itemCount: 8));
    }

    if (_error != null) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ErrorCard(
            title: _error == context.l10n.errorNoTracksFound
                ? null
                : context.l10n.collectionPlaylistLoadError,
            error: _error!,
            colorScheme: colorScheme,
            onRetry: _fetchTracksIfNeeded,
          ),
        ),
      );
    }

    if (_tracks.isEmpty && materialRefreshedLayout(context)) {
      return SliverToBoxAdapter(
        child: EmptyState(
          icon: Icons.queue_music,
          title: context.l10n.errorNoTracksFound,
        ),
      );
    }
    if (_tracks.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Center(
            child: Text(
              context.l10n.errorNoTracksFound,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      );
    }

    final tracks = _tracks;
    final ids = _selection.ids;
    if (isDesktopPlatform) {
      _historySnapshot.update(tracks);
      final existingHistoryKeys = ref.watch(
        downloadHistoryVisibleBatchExistsProvider(_historySnapshot.request),
      );
      final inHistory = [
        for (final key in _historySnapshot.lookupKeys)
          existingHistoryKeys.contains(key),
      ];
      void activate(int index) => TrackListTile.activate(
        context,
        ref,
        tracks[index],
        isInHistory: inHistory[index],
        queue: tracks,
        queueIndex: index,
        onDownload: ({bool forceQualityPicker = false}) => _downloadTrack(
          context,
          tracks[index],
          playlistPosition: index + 1,
          forceQualityPicker: forceQualityPicker,
        ),
      );
      _activateDesktopRow = activate;
      return TrackListTable(
        tracks: tracks,
        ids: ids,
        isInHistory: inHistory,
        selectedIds: selectedIds,
        onSelect: applyDesktopClick,
        onActivate: activate,
        showArtwork: true,
        showAlbum: true,
      );
    }
    final history = _historySnapshot.historyFor(tracks);
    return SliverPadding(
      padding: EdgeInsets.symmetric(
        horizontal: wideListInset(context),
      ).copyWith(top: collectionRunTopGap(context)),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          final track = tracks[index];
          final selectionId = ids[index];
          // Material joins the rows into one connected list.
          return TrackCardSegment.at(
            key: ValueKey(selectionId),
            index: index,
            count: tracks.length,
            child: slideSelectRow(
              selectionId,
              StaggeredListItem(
                index: index,
                child: TrackListTile(
                  track: track,
                  history: history(index),
                  queue: tracks,
                  queueIndex: index,
                  isSelectionMode: isSelectionMode,
                  isSelected: selectedIds.contains(selectionId),
                  onToggleSelection: () => toggleSelection(selectionId),
                  onEnterSelectionMode: () => holdToSelect(selectionId),
                  onDownload: ({bool forceQualityPicker = false}) =>
                      _downloadTrack(
                        context,
                        track,
                        playlistPosition: index + 1,
                        forceQualityPicker: forceQualityPicker,
                      ),
                  leadingArtwork: true,
                  leading: track.coverUrl != null
                      ? DownloadableCover(
                          coverUrl: track.coverUrl,
                          baseName: '${track.artistName} - ${track.name}',
                          enabled: !isSelectionMode,
                          child: CachedCoverImage(
                            imageUrl: track.coverUrl!,
                            width: 48,
                            height: 48,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        )
                      : Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.music_note,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                ),
              ),
            ),
          );
        }, childCount: tracks.length),
      ),
    );
  }

  void _downloadTrack(
    BuildContext context,
    Track track, {
    int? playlistPosition,
    bool forceQualityPicker = false,
  }) {
    downloadSingleTrack(
      context,
      ref,
      track,
      recommendedService: _recommendedDownloadService(),
      playlistName: _playlistName,
      playlistPosition: playlistPosition,
      forceQualityPicker: forceQualityPicker,
    );
  }

  Future<void> _downloadAll(BuildContext context) async {
    await queueTracksSkippingDownloaded(
      context,
      ref,
      _tracks,
      artistNameForPicker: _playlistName,
      recommendedService: _recommendedDownloadService(),
      playlistName: _playlistName,
    );
  }
}
