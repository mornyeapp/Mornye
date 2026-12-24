import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/models/album_track_order.dart';
import 'package:mornye/providers/album_track_sort_provider.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/providers/deleted_library_files.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/song_leftovers_provider.dart';
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/controllers/confirm_and_delete_tracks.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/widgets/album_gap_fill_sheet.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/collection_suggestions_section.dart';
import 'package:mornye/widgets/album_related_shelves.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/album_track_tile.dart';
import 'package:mornye/widgets/library_album_rows.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';
import 'package:mornye/widgets/motion_header_banner.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

class DownloadedAlbumScreen extends ConsumerStatefulWidget
    implements WideContentPage {
  final String albumName;
  final String artistName;
  final String? coverUrl;

  const DownloadedAlbumScreen({
    super.key,
    required this.albumName,
    required this.artistName,
    this.coverUrl,
  });

  @override
  ConsumerState<DownloadedAlbumScreen> createState() =>
      _DownloadedAlbumScreenState();
}

class _DownloadedAlbumScreenState extends ConsumerState<DownloadedAlbumScreen>
    with
        SelectionModeMixin<DownloadedAlbumScreen>,
        LibraryAlbumRows<DownloadedAlbumScreen, DownloadHistoryItem>,
        CollapsingHeaderScrollMixin<DownloadedAlbumScreen> {
  bool _embeddedCoverRefreshScheduled = false;
  List<DownloadHistoryItem>? _albumTracksSourceCache;
  AlbumTrackOrder<DownloadHistoryItem>? _albumTrackOrderCache;
  Map<String, int>? _albumTrackRanksCache;
  List<DownloadHistoryItem>? _embeddedCoverSourceCache;
  String? _embeddedCoverPathCache;
  bool _embeddedCoverPathResolved = false;
  final _backdrop = CollectionBackdrop();

  /// Whether the header shows the centered cover of a Mornye phone.
  bool _centeredCover = false;

  @override
  double get titleRevealOffset => _centeredCover
      ? mornyeCenteredTitleOffset(context)
      : super.titleRevealOffset;

  @override
  void initState() {
    super.initState();
    DownloadedEmbeddedCoverResolver.previewsCleared.addListener(
      _onEmbeddedCoverChanged,
    );
  }

  @override
  void dispose() {
    DownloadedEmbeddedCoverResolver.previewsCleared.removeListener(
      _onEmbeddedCoverChanged,
    );
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant DownloadedAlbumScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.albumName != widget.albumName ||
        oldWidget.artistName != widget.artistName) {
      _clearAlbum();
    }
  }

  AlbumTrackSortKey get _sortKey =>
      (album: widget.albumName, artist: widget.artistName);

  LibraryAlbumId get _albumId => (
    key: LibraryDatabase.albumKeyFor(widget.albumName, null, widget.artistName),
    name: widget.albumName,
    artist: widget.artistName,
  );

  /// Read when a menu opens; the page watches it.
  AlbumGap? get _gap => ref.read(libraryAlbumGapProvider(_albumId)).value;

  AlbumTrackOrder<DownloadHistoryItem> _getAlbumOrder(
    List<DownloadHistoryItem> allItems,
    Map<String, int>? ranks,
  ) {
    final cached = _albumTrackOrderCache;
    if (cached != null &&
        identical(allItems, _albumTracksSourceCache) &&
        mapEquals(ranks, _albumTrackRanksCache)) {
      return cached;
    }

    final order = AlbumTrackOrder(
      allItems,
      discNumber: (track) => track.discNumber,
      trackNumber: (track) => track.trackNumber,
      trackName: (track) => track.trackName,
      ranks: ranks,
    );

    _clearAlbum();
    _albumTracksSourceCache = allItems;
    _albumTrackRanksCache = ranks;
    _albumTrackOrderCache = order;
    return order;
  }

  void _clearAlbum() {
    _albumTracksSourceCache = null;
    _albumTrackRanksCache = null;
    _albumTrackOrderCache = null;
    _embeddedCoverSourceCache = null;
    _embeddedCoverPathCache = null;
    _embeddedCoverPathResolved = false;
  }

  @override
  Future<void> deleteAlbumSelection(
    List<DownloadHistoryItem> currentTracks,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final tracksById = {
      for (final track in selectedAlbumTracks(currentTracks)) track.id: track,
    };

    await confirmAndDeleteTracks(
      context: context,
      ids: selectedIds.toList(),
      deleteItem: (id) async {
        final item = tracksById[id];
        if (item == null) return false;
        return container.read(songLeftoversProvider).delete(item.filePath);
      },
      persistDeletedItems: (ids) => removeDeletedLibraryFileEntries(
        container,
        ids.map((id) => tracksById[id]!.filePath),
      ),
      onExitSelectionMode: exitSelectionMode,
    );
  }

  Future<void> _openFile(
    DownloadHistoryItem track, {
    List<DownloadHistoryItem> queueItems = const [],
  }) async {
    try {
      await ref
          .read(playbackProvider.notifier)
          .playHistoryQueue(
            queueItems.isNotEmpty ? queueItems : [track],
            startItem: track,
          );
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  @override
  String get albumArtist => widget.artistName;

  @override
  UnifiedLibraryItem albumItem(DownloadHistoryItem track) =>
      UnifiedLibraryItem.fromDownloadHistory(track);

  @override
  Future<void> playAlbumRow(List<DownloadHistoryItem> tracks, int index) =>
      _openFile(tracks[index], queueItems: tracks);

  @override
  PlaybackRowKey albumRowKey(DownloadHistoryItem track) =>
      (id: track.id, path: track.filePath);

  void _onEmbeddedCoverChanged() {
    if (!mounted || _embeddedCoverRefreshScheduled) return;
    _embeddedCoverRefreshScheduled = true;
    _embeddedCoverPathResolved = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _embeddedCoverRefreshScheduled = false;
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  Future<void> openAlbumRow(
    List<DownloadHistoryItem> navigationItems,
    int navigationIndex,
  ) => openDownloadedTrackDetails(
    context,
    navigationItems[navigationIndex],
    navigationItems: navigationItems,
    navigationIndex: navigationIndex,
    onCoverChanged: _onEmbeddedCoverChanged,
  );

  @override
  Widget build(BuildContext context) {
    final tracksValue = ref.watch(
      downloadedAlbumTracksProvider(
        DownloadedAlbumTracksRequest(
          albumName: widget.albumName,
          artistName: widget.artistName,
        ),
      ),
    );
    final ranks = ref.watch(albumTrackRanksProvider(_sortKey));
    final order = tracksValue.maybeWhen(
      data: (items) => _getAlbumOrder(items, ranks),
      orElse: () => null,
    );

    final tracks = order?.tracks ?? const <DownloadHistoryItem>[];
    // Keep a selection across a pending refresh, but release its rows on
    // a completed empty read or an error.
    if (order != null || !tracksValue.isLoading) {
      if (order == null) _clearAlbum();
      updateAlbumRows(tracks, _sortKey);
    }
    if (order == null || tracks.isEmpty) {
      return Scaffold(
        appBar: DesktopTopRowBar(bar: AppBar(title: Text(widget.albumName))),
        body: Center(
          child: tracksValue.isLoading
              ? const AppLoadingIndicator()
              : Text(context.l10n.noTracksFoundForAlbum),
        ),
      );
    }

    if (context.isMornye) {
      return MornyeArtistSurface(
        imageSource: _resolveAlbumEmbeddedCoverPath(tracks) ?? widget.coverUrl,
        neutralActions: true,
        child: Builder(builder: (context) => _buildPage(context, order)),
      );
    }
    return _buildPage(context, order);
  }

  Widget _buildPage(
    BuildContext context,
    AlbumTrackOrder<DownloadHistoryItem> order,
  ) {
    final tracks = order.tracks;
    final colorScheme = Theme.of(context).colorScheme;
    final qualityLabelMode = ref.watch(
      settingsProvider.select((s) => s.libraryQualityLabelMode),
    );
    // A complete album keeps its rows when the tag check returns null.
    final gap = ref.watch(
      libraryAlbumGapProvider(_albumId).select((result) => result.value),
    );
    return DesktopListScope(
      onSelectAll: () => selectAll(slideSelectIds),
      onClearSelection: isSelectionMode ? exitSelectionMode : null,
      onDelete: isSelectionMode ? () => deleteAlbumSelection(tracks) : null,
      onActivate: () {
        final anchor = tracks
            .where((track) => track.id == selectionAnchorId)
            .firstOrNull;
        if (anchor != null) _openFile(anchor, queueItems: tracks);
      },
      child: CollectionScaffold(
        scrollController: scrollController,
        isSelectionMode: showsSelectionBar,
        onExitSelectionMode: exitSelectionMode,
        appBar: _buildAppBar(context, colorScheme, tracks, qualityLabelMode),
        slivers: [
          if (isDesktopPlatform)
            buildAlbumTable(context, tracks)
          else
            buildLibraryAlbumTrackList(
              context,
              order: order,
              id: (track) => track.id,
              discNumber: (track) => track.discNumber,
              itemBuilder: (context, track, index) => buildAlbumTile(
                tracks,
                index,
                title: track.trackName,
                artist: track.artistName,
                number: track.trackNumber,
                format: track.format,
                duration: track.duration,
                fileName: track.safFileName,
              ),
            ),
          CollectionEndSliver(
            key: ValueKey((widget.albumName, widget.artistName)),
            builder: (context) {
              return [
                if (!showsSelectionBar) AlbumMissingSongsSliver(gap: gap),
                if (context.isMornye)
                  buildTrackListFooter(
                    context,
                    colorScheme,
                    albumActions.tracks,
                    albumLayout: true,
                  ),
                if (!showsSelectionBar) ...[
                  CollectionSuggestionsSliver(
                    albumLayout: true,
                    collectionKey:
                        'downloaded-album:${widget.artistName}:${widget.albumName}',
                    tracks: [
                      for (final item in tracks)
                        // History IDs need a lookup by the extension.
                        Track(
                          id: item.spotifyId ?? item.id,
                          name: item.trackName,
                          artistName: item.artistName,
                          albumName: item.albumName,
                          duration: item.duration ?? 0,
                          isrc: item.isrc,
                        ),
                    ],
                  ),
                  LibraryAlbumRelatedShelves(
                    albumName: widget.albumName,
                    artistName: widget.artistName,
                    tracks: albumActions.tracks,
                    genres: [for (final item in tracks) item.genre],
                  ),
                ],
              ];
            },
          ),
        ],
        selectionBarBuilder: showsSelectionBar
            ? albumSelectionBar(tracks)
            : null,
      ),
    );
  }

  String? _resolveAlbumEmbeddedCoverPath(List<DownloadHistoryItem> tracks) {
    if (_embeddedCoverPathResolved &&
        identical(tracks, _embeddedCoverSourceCache)) {
      return _embeddedCoverPathCache;
    }

    _embeddedCoverSourceCache = tracks;
    _embeddedCoverPathResolved = true;

    if (tracks.isEmpty) {
      _embeddedCoverPathCache = null;
      return null;
    }

    _embeddedCoverPathCache = DownloadedEmbeddedCoverResolver.resolve(
      tracks.first.filePath,
      onChanged: _onEmbeddedCoverChanged,
    );
    return _embeddedCoverPathCache;
  }

  Widget _buildAppBar(
    BuildContext context,
    ColorScheme colorScheme,
    List<DownloadHistoryItem> tracks,
    String qualityLabelMode,
  ) {
    final expandedHeight = calculateExpandedHeight(context);
    final embeddedCoverPath = _resolveAlbumEmbeddedCoverPath(tracks);
    // Only a found cover changes the header, not the lookup finishing.
    final motion = context.isMornye && !MediaQuery.disableAnimationsOf(context)
        ? ref.watch(
            songMotionArtworkProvider((
              album: widget.albumName,
              artist: tracks.first.artistName,
              source: tracks.first.filePath,
            )).select((lookup) => lookup.value),
          )
        : null;
    List<List<ContextMenuAction>> menuGroups({
      bool play = true,
      List<ContextMenuAction>? transfers,
    }) => [
      ...libraryTrackMenuGroups(
        context,
        ref,
        items: albumActions.items,
        onPlay: play ? () => _playAll(tracks) : null,
        playlistName: albumActions.playlistName,
      ),
      ?transfers,
      albumGapMenuActions(context, ref, _gap),
    ];

    final cacheWidth = detailHeaderCoverCacheWidth(context);
    final bgCacheWidth = !context.isMornye
        ? metadataBackdropCacheExtent(context)
        : cacheWidth;
    Widget buildBackground() => embeddedCoverPath != null
        ? LocalOrNetworkCoverImage(
            url: embeddedCoverPath,
            localCacheWidth: bgCacheWidth,
            placeholder: (_) => Container(color: colorScheme.surface),
          )
        : widget.coverUrl != null
        ? CachedNetworkImage(
            imageUrl: highResCoverUrl(widget.coverUrl) ?? widget.coverUrl!,
            cacheKey: coverCacheKey(
              highResCoverUrl(widget.coverUrl) ?? widget.coverUrl!,
              width: bgCacheWidth,
            ),
            fit: BoxFit.cover,
            memCacheWidth: bgCacheWidth,
            cacheManager: CoverCacheManager.instance,
            placeholder: (_, _) => Container(color: colorScheme.surface),
            errorWidget: (_, _, _) => Container(color: colorScheme.surface),
          )
        : Container(
            color: colorScheme.surfaceContainerHighest,
            child: Icon(
              Icons.album,
              size: 80,
              color: colorScheme.onSurfaceVariant,
            ),
          );

    final background = _backdrop.resolve(context, (
      embeddedCoverPath,
      embeddedCoverPath == null ? widget.coverUrl : null,
      bgCacheWidth,
      colorScheme,
    ), buildBackground);

    // A Mornye album centers its cover; only an animated cover fills the top.
    final immersive = context.isMornye && motion != null;
    _centeredCover = context.isMornye && !immersive && !isDesktopPlatform;
    return AlbumDetailHeader(
      title: widget.albumName,
      immersive: immersive,
      squareArtwork: motion == null,
      expandedHeight: expandedHeight,
      showTitleInAppBar: false,
      showTitleListenable: showTitleNotifier,
      background: motion == null
          ? background
          : MotionHeaderBanner(videoUrl: motion.source, fallback: background),
      paletteSource: embeddedCoverPath ?? widget.coverUrl,
      blurAndScrimBackground:
          embeddedCoverPath != null || widget.coverUrl != null,
      coverBuilder: (context, coverSize) => CoverViewerTap(
        cover: embeddedCoverPath ?? widget.coverUrl,
        songFile: tracks.first.filePath,
        title: widget.albumName,
        artist: widget.artistName,
        enabled: embeddedCoverPath != null || widget.coverUrl != null,
        child: _buildSquareCover(
          context,
          colorScheme,
          embeddedCoverPath,
          coverSize,
          cacheWidth,
        ),
      ),
      subtitle: libraryAlbumSubtitle(context, widget.artistName),
      meta: libraryAlbumDetailsMeta(
        context,
        albumActions.details(qualityLabelMode),
        countLabel: context.l10n.downloadedAlbumDownloadedCount(tracks.length),
      ),
      appBarActions: [
        albumActions.toolbar(
          context,
          (transfers) => menuGroups(play: false, transfers: transfers),
        ),
      ],
      actions: AlbumPlayActions(
        playLabel: context.l10n.tooltipPlay,
        shuffleTooltip: context.l10n.actionShuffle,
        onPlay: () => _playAll(tracks),
        onShuffle: () => _shuffleAll(tracks),
        showShuffle: ref.watch(playerUiEnabledProvider),
        onAddToPlaylist: () => showAddTracksToPlaylistSheet(
          Navigator.of(context, rootNavigator: true).context,
          ref,
          albumActions.tracks,
          playlistNamePrefill: albumActions.playlistName,
        ),
      ),
      moreMenu: menuGroups,
    );
  }

  Widget _buildSquareCover(
    BuildContext context,
    ColorScheme colorScheme,
    String? embeddedCoverPath,
    double coverSize,
    int cacheWidth,
  ) {
    Widget placeholder() => Container(
      color: colorScheme.surfaceContainerHighest,
      child: Icon(Icons.album, size: 48, color: colorScheme.onSurfaceVariant),
    );

    if (embeddedCoverPath != null) {
      return Image.file(
        File(embeddedCoverPath),
        fit: BoxFit.cover,
        width: coverSize,
        height: coverSize,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => placeholder(),
      );
    }

    final coverUrl = widget.coverUrl;
    if (coverUrl != null && coverUrl.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: highResCoverUrl(coverUrl) ?? coverUrl,
        cacheKey: coverCacheKey(
          highResCoverUrl(coverUrl) ?? coverUrl,
          width: cacheWidth,
        ),
        fit: BoxFit.cover,
        width: coverSize,
        height: coverSize,
        memCacheWidth: cacheWidth,
        cacheManager: CoverCacheManager.instance,
        placeholder: (_, _) => placeholder(),
        errorWidget: (_, _, _) => placeholder(),
      );
    }

    return placeholder();
  }

  Future<void> _playAll(List<DownloadHistoryItem> tracks) async {
    if (tracks.isEmpty) return;
    await ref.read(musicPlayerControllerProvider).setShuffle(false);
    await _openFile(tracks.first, queueItems: tracks);
  }

  Future<void> _shuffleAll(List<DownloadHistoryItem> tracks) async {
    if (tracks.isEmpty) return;
    await ref.read(musicPlayerControllerProvider).setShuffle(true);
    await _openFile(
      tracks[Random().nextInt(tracks.length)],
      queueItems: tracks,
    );
  }

  @override
  Future<void> reEnrichAlbumSelection(
    List<DownloadHistoryItem> allTracks,
    ReEnrichTask task,
  ) async {
    await reEnrichLibraryTracks(
      context,
      ref,
      selectedAlbumItems(allTracks),
      task: task,
      isActive: () => mounted,
      onSelectionHide: () async {
        setState(() => isSelectionMode = false);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      },
      onSelectionRestore: () => setState(() => isSelectionMode = true),
      onComplete: () {
        _onEmbeddedCoverChanged();
        exitSelectionMode();
      },
    );
  }
}
