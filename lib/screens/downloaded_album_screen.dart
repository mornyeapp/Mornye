import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/models/album_track_order.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/settings.dart' show AppSettings;
import 'package:mornye/providers/album_track_sort_provider.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/providers/deleted_library_files.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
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
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/album_track_tile.dart';
import 'package:mornye/widgets/library_album_rows.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart'
    show mornyePicksInChrome;
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';

class DownloadedAlbumScreen extends ConsumerStatefulWidget
    implements WideContentPage {
  final String albumName;
  final String artistName;
  final String? coverUrl;

  /// A song of the album whose picture the opened card already shows, so the
  /// page has the same one before its songs are read.
  final String? sampleFile;

  const DownloadedAlbumScreen({
    super.key,
    required this.albumName,
    required this.artistName,
    this.coverUrl,
    this.sampleFile,
  });

  @override
  ConsumerState<DownloadedAlbumScreen> createState() =>
      _DownloadedAlbumScreenState();
}

class _DownloadedAlbumScreenState extends ConsumerState<DownloadedAlbumScreen>
    with
        SelectionModeMixin<DownloadedAlbumScreen>,
        CollapsingHeaderScrollMixin<DownloadedAlbumScreen>,
        LibraryAlbumRows<DownloadedAlbumScreen, DownloadHistoryItem> {
  bool _embeddedCoverRefreshScheduled = false;
  List<DownloadHistoryItem>? _albumTracksSourceCache;
  AlbumTrackOrder<DownloadHistoryItem>? _albumTrackOrderCache;
  Map<String, int>? _albumTrackRanksCache;
  List<DownloadHistoryItem>? _embeddedCoverSourceCache;
  String? _embeddedCoverPathCache;
  bool _embeddedCoverPathResolved = false;

  /// Whether the page opened before its songs: they fade in as one.
  bool _loadedLate = false;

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

  @override
  Future<void> playAlbumRow(List<DownloadHistoryItem> tracks, int index) async {
    try {
      await ref
          .read(playbackProvider.notifier)
          .playHistoryQueue(tracks, startItem: tracks[index]);
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  @override
  UnifiedLibraryItem albumItem(DownloadHistoryItem track) =>
      UnifiedLibraryItem.fromDownloadHistory(track);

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
      // The index can change while this album is visible. Keep its header
      // and the current scroll position until the next result is ready.
      skipLoadingOnReload: true,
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
    // The page opens with its cover and name while the songs are read.
    final loading = tracks.isEmpty && tracksValue.isLoading;
    if (loading) {
      _loadedLate = true;
      if (selectedIds.isEmpty) updateAlbumRows(tracks, _sortKey);
    } else if (tracks.isEmpty) {
      return Scaffold(
        appBar: DesktopTopRowBar(bar: AppBar(title: Text(widget.albumName))),
        body: Center(child: Text(context.l10n.noTracksFoundForAlbum)),
      );
    }

    if (context.isMornye) {
      return MornyeArtistSurface(
        imageSource: _resolveAlbumEmbeddedCoverPath(tracks) ?? widget.coverUrl,
        neutralActions: true,
        child: Builder(
          builder: (context) => _buildPage(context, order, loading: loading),
        ),
      );
    }
    return _buildPage(context, order, loading: loading);
  }

  Widget _buildPage(
    BuildContext context,
    AlbumTrackOrder<DownloadHistoryItem>? order, {
    required bool loading,
  }) {
    final tracks = order?.tracks ?? const <DownloadHistoryItem>[];
    final (qualityLabelMode, showDuration) = ref.watch(
      settingsProvider.select(
        (s) => (
          s.libraryQualityLabelMode,
          s.albumTrackTime != AlbumTrackTime.hidden,
        ),
      ),
    );
    // A complete album keeps its rows when the tag check returns null.
    final gap = ref.watch(
      libraryAlbumGapProvider(_albumId).select((result) => result.value),
    );
    return albumShortcuts(
      tracks,
      child: CollectionScaffold(
        scrollController: scrollController,
        isSelectionMode: showsSelectionBar,
        onExitSelectionMode: exitSelectionMode,
        rowsHoldPlayer: true,
        loading: loading,
        appBar: buildAlbumHeader(
          context,
          tracks,
          qualityLabelMode: qualityLabelMode,
          // Its line stays free until the songs are counted.
          countLabel: loading
              ? ''
              : context.l10n.downloadedAlbumDownloadedCount(tracks.length),
          songFile: tracks.firstOrNull?.filePath,
          songArtist: tracks.firstOrNull?.artistName,
          coverPath: _resolveAlbumEmbeddedCoverPath(tracks),
          coverUrl: widget.coverUrl,
          menuGroups: (_, transfers) => [
            ...libraryTrackMenuGroups(
              context,
              ref,
              items: albumActions.items,
              onPlay: transfers == null ? () => playAlbum(tracks) : null,
              playlistName: albumActions.playlistName,
            ),
            ?transfers,
            albumGapMenuActions(context, ref, _gap),
          ],
        ),
        slivers: [
          LoadedSliverFadeIn(
            key: const ValueKey('downloaded-album-tracks'),
            loading: loading,
            sliver: loading || order == null
                ? SliverToBoxAdapter(
                    child: RepaintBoundary(
                      child: AlbumTrackListSkeleton(
                        itemCount: 8,
                        showArtistLine: true,
                        showQuality:
                            qualityLabelMode !=
                            AppSettings.libraryQualityLabelFileFormat,
                        showDuration: showDuration,
                      ),
                    ),
                  )
                : isDesktopPlatform
                ? buildAlbumTable(context, tracks)
                : buildLibraryAlbumTrackList(
                    context,
                    order: order,
                    id: (track) => track.id,
                    discNumber: (track) => track.discNumber,
                    animate: !_loadedLate,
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
          ),
          if (!loading)
            albumActions.footer(
              LibraryItemSource.downloaded,
              gap,
              showRelated: !showsSelectionBar,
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

    String? resolve(String? file) => file == null || file.isEmpty
        ? null
        : DownloadedEmbeddedCoverResolver.resolve(
            file,
            onChanged: _onEmbeddedCoverChanged,
          );
    // The card's picture stays until the first song's own is ready.
    _embeddedCoverPathCache =
        resolve(tracks.firstOrNull?.filePath) ??
        (_loadedLate ? resolve(widget.sampleFile) : null);
    return _embeddedCoverPathCache;
  }

  @override
  Future<void> reEnrichAlbumSelection(
    List<DownloadHistoryItem> allTracks,
    ReEnrichTask task,
  ) async {
    // A song's own menu starts this without a selection to go back to.
    final selecting = isSelectionMode;
    await reEnrichLibraryTracks(
      context,
      ref,
      selectedAlbumItems(allTracks),
      task: task,
      isActive: () => mounted,
      onSelectionHide: () async {
        // The sheet rises over Mornye's bar, a part of the shell.
        if (mornyePicksInChrome(context)) return;
        setState(() => isSelectionMode = false);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      },
      onSelectionRestore: () => setState(() => isSelectionMode = selecting),
      onComplete: () {
        _onEmbeddedCoverChanged();
        exitSelectionMode();
      },
    );
  }
}
