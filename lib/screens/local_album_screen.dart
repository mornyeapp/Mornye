import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/album_track_sort_provider.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/services/library_album_artwork.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/widgets/album_gap_fill_sheet.dart';
import 'package:mornye/models/album_track_order.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/providers/deleted_library_files.dart';
import 'package:mornye/providers/library_album_artwork_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/song_leftovers_provider.dart';
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/controllers/confirm_and_delete_tracks.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/collection_suggestions_section.dart';
import 'package:mornye/widgets/album_related_shelves.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/link/link_library_actions.dart';
import 'package:mornye/services/link/link_library_jobs.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/album_track_tile.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/library_album_rows.dart';
import 'package:mornye/widgets/local_library_artwork_builder.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';
import 'package:mornye/widgets/motion_header_banner.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

final _log = AppLogger('LocalAlbum');

class LocalAlbumScreen extends ConsumerStatefulWidget
    implements WideContentPage {
  final String albumName;
  final String artistName;
  final String? coverPath;
  final List<LocalLibraryItem> tracks;
  final Future<List<LocalLibraryItem>> Function()? loadTracks;

  const LocalAlbumScreen({
    super.key,
    required this.albumName,
    required this.artistName,
    this.coverPath,
    this.tracks = const [],
    this.loadTracks,
  });

  @override
  ConsumerState<LocalAlbumScreen> createState() => _LocalAlbumScreenState();
}

class _LocalAlbumScreenState extends ConsumerState<LocalAlbumScreen>
    with
        SelectionModeMixin<LocalAlbumScreen>,
        LibraryAlbumRows<LocalAlbumScreen, LocalLibraryItem>,
        CollapsingHeaderScrollMixin<LocalAlbumScreen> {
  late AlbumTrackOrder<LocalLibraryItem> _trackOrder;
  Map<String, int>? _trackRanks;
  List<LocalLibraryItem> get _sortedTracksCache => _trackOrder.tracks;
  List<LocalLibraryItem>? _loadedTracks;
  bool _loadingTracks = false;
  Object? _loadError;
  int _loadGeneration = 0;
  final _backdrop = CollectionBackdrop();
  ({String? cover, String? file})? _artworkSource;
  late PlaybackRowIndex<LocalLibraryItem> _playbackRows;

  LibraryAlbumId? get _albumId {
    final song = _sortedTracksCache.firstOrNull;
    if (song == null) return null;
    return (
      key: LibraryDatabase.albumKeyFor(
        song.albumName,
        song.albumArtist,
        song.artistName,
      ),
      name: widget.albumName,
      artist: widget.artistName,
    );
  }

  /// Read when a menu opens; the page watches it.
  AlbumGap? get _gap => switch (_albumId) {
    final album? => ref.read(libraryAlbumGapProvider(album)).value,
    _ => null,
  };

  /// Songs deleted from this page; the songs it was given still hold them.
  final Set<String> _deletedIds = {};

  /// Whether the header shows the centered cover of a Mornye phone.
  bool _centeredCover = false;

  @override
  double get titleRevealOffset => _centeredCover
      ? mornyeCenteredTitleOffset(context)
      : super.titleRevealOffset;

  void _showCueVirtualTrackSnackBar() {
    showAppSnackBar(
      context,
      content: Text(
        context.l10n.trackCueSplitFirst(context.l10n.cueSplitButton),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _rebuildTrackCaches();
    _loadTracks();
  }

  Future<void> _loadTracks() async {
    final loader = widget.loadTracks;
    if (loader == null) return;
    final generation = ++_loadGeneration;
    _loadingTracks = true;
    _loadError = null;
    // The page stays mounted while a committed pop shrinks it. A back
    // gesture that can still be cancelled leaves the route active.
    bool acceptsResult() =>
        mounted &&
        generation == _loadGeneration &&
        ModalRoute.isActiveOf(context) != false;
    try {
      // Even a synchronous throw must reach the route check after initState.
      final tracks = await Future.sync(loader);
      if (!acceptsResult()) return;
      _loadedTracks = tracks;
    } catch (error) {
      if (!acceptsResult()) return;
      _loadError = error;
    }
    _loadingTracks = false;
    setState(_rebuildTrackCaches);
  }

  /// Reads the album again after the Library changed, keeping the rows shown
  /// until the new ones are here.
  Future<void> _refreshTracks() async {
    if (_loadingTracks) return;
    final albumKey = widget.tracks.firstOrNull?.albumKey;
    final loader =
        widget.loadTracks ??
        (albumKey == null
            ? null
            : () async => [
                for (final row
                    in await LibraryDatabase.instance
                        .getQueueLocalAlbumTracksByKey(albumKey))
                  LocalLibraryItem.fromJson(row),
              ]);
    if (loader == null) return;
    final generation = ++_loadGeneration;
    try {
      final tracks = await loader();
      if (!mounted || generation != _loadGeneration) return;
      _loadedTracks = tracks;
      _loadError = null;
      setState(_rebuildTrackCaches);
    } catch (error) {
      _log.w('Could not read the album again: ${error.runtimeType}');
    }
  }

  @override
  void didUpdateWidget(covariant LocalAlbumScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverPath != widget.coverPath) _artworkSource = null;
    if (!identical(oldWidget.tracks, widget.tracks) ||
        oldWidget.tracks.length != widget.tracks.length ||
        oldWidget.loadTracks != widget.loadTracks) {
      _loadGeneration++;
      _loadedTracks = null;
      _loadingTracks = false;
      _loadError = null;
      _rebuildTrackCaches();
      _loadTracks();
    }
  }

  void _rebuildTrackCaches() {
    _artworkSource = null;
    _playbackRows = PlaybackRowIndex(albumRowKey);
    _trackOrder = AlbumTrackOrder(
      (_loadedTracks ?? widget.tracks).where(
        (track) => !_deletedIds.contains(track.id),
      ),
      discNumber: (track) => track.discNumber,
      trackNumber: (track) => track.trackNumber,
      trackName: (track) => track.trackName,
      ranks: _trackRanks,
    );
  }

  @override
  Future<void> deleteAlbumSelection(
    List<LocalLibraryItem> currentTracks,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final tracksById = {
      for (final track in selectedAlbumTracks(currentTracks)) track.id: track,
    };
    final selected = tracksById.values.map(albumItem).toList();
    if (hasLinkLibrarySongs(container, selected)) {
      await runLinkLibraryAction(
        context,
        container,
        selected,
        LinkLibraryAction.delete,
        onAccepted: () {
          if (mounted) exitSelectionMode();
        },
      );
      return;
    }
    final libraryNotifier = ref.read(localLibraryProvider.notifier);
    var deletedIds = const <String>[];

    final deletedCount = await confirmAndDeleteTracks(
      context: context,
      ids: selectedIds.toList(),
      deleteItem: (id) async {
        final item = tracksById[id];
        if (item == null) return false;
        if (!isCueVirtualPath(item.filePath)) {
          final deleted = await ref
              .read(songLeftoversProvider)
              .delete(item.filePath);
          if (!deleted) return false;
        }
        return true;
      },
      persistDeletedItems: (ids) async {
        deletedIds = ids;
        final items = ids.map((id) => tracksById[id]!);
        await removeDeletedLibraryFileEntries(
          container,
          items
              .where((item) => !isCueVirtualPath(item.filePath))
              .map((item) => item.filePath),
        );
        await libraryNotifier.removeItems(
          items
              .where((item) => isCueVirtualPath(item.filePath))
              .map((item) => item.id),
        );
      },
      onExitSelectionMode: exitSelectionMode,
    );

    if (!mounted) return;
    if (deletedCount == currentTracks.length) {
      Navigator.pop(context);
    } else if (deletedIds.isNotEmpty) {
      setState(() {
        _deletedIds.addAll(deletedIds);
        _rebuildTrackCaches();
      });
    }
  }

  /// Another app would play a CUE track's whole audio file.
  bool get _refusesCueTracks =>
      ref.read(settingsProvider).playerMode != 'internal';

  Future<void> _openFile(LocalLibraryItem track) async {
    if (_refusesCueTracks && isCueVirtualPath(track.filePath)) {
      _showCueVirtualTrackSnackBar();
      return;
    }
    try {
      await ref
          .read(playbackProvider.notifier)
          .playLocalLibraryQueue(_sortedTracksCache, startItem: track);
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  @override
  String get albumArtist => widget.artistName;

  @override
  UnifiedLibraryItem albumItem(LocalLibraryItem track) =>
      UnifiedLibraryItem.fromLocalLibrary(track);

  @override
  Future<void> playAlbumRow(List<LocalLibraryItem> tracks, int index) =>
      _openFile(tracks[index]);

  @override
  Future<void> openAlbumRow(List<LocalLibraryItem> rows, int index) async {
    final track = rows[index];
    final tracks = _sortedTracksCache;
    await prepareTrackDetailsCover(
      context,
      track.filePath,
      fallback: track.coverPath,
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      slidePageRoute<void>(
        page: TrackMetadataScreen(
          localItem: track,
          localNavigationItems: tracks,
          navigationIndex: identical(rows, tracks)
              ? index
              : tracks.indexWhere((item) => item.id == track.id),
        ),
      ),
    );
  }

  /// A row matches the player by its file, so playlist playback, which uses
  /// the file path rather than the Library row ID, marks it too.
  @override
  PlaybackRowKey albumRowKey(LocalLibraryItem track) =>
      (id: track.id, path: track.filePath);

  /// Only the source is stable. A missing cover can still be found later.
  ({String? cover, String? file}) _findArtworkSource() {
    final albumCover = widget.coverPath?.trim();
    final specified = albumCover?.isNotEmpty == true;
    for (final track in _sortedTracksCache) {
      final cover = track.coverPath;
      if (specified ? cover == albumCover : cover?.isNotEmpty == true) {
        return (cover: cover, file: track.filePath);
      }
    }
    final first = _sortedTracksCache.firstOrNull;
    return (
      cover: specified ? albumCover : first?.coverPath,
      file: first?.filePath,
    );
  }

  @override
  Widget build(BuildContext context) {
    // A song edited, converted or deleted, from this page or its song page.
    ref.listen(localLibraryIndexRevisionProvider, (_, _) => _refreshTracks());
    final ranks = ref.watch(albumTrackRanksProvider(_sortKey));
    if (!mapEquals(ranks, _trackRanks)) {
      _trackRanks = ranks;
      _rebuildTrackCaches();
    }
    final artwork = _artworkSource ??= _findArtworkSource();
    // Songs handed to the page keep the covers they had when it opened, so
    // a cover found from here shows from its record.
    final foundCover = _foundCover();
    return LocalLibraryArtworkBuilder(
      coverPath: artwork.cover ?? foundCover,
      filePath: artwork.file,
      builder: (context, coverPath) => context.isMornye
          ? MornyeArtistSurface(
              imageSource: coverPath,
              neutralActions: true,
              child: Builder(
                builder: (context) => _buildPage(context, coverPath),
              ),
            )
          : _buildPage(context, coverPath),
    );
  }

  Widget _buildPage(BuildContext context, String? coverPath) {
    final colorScheme = Theme.of(context).colorScheme;
    final (qualityLabelMode, showDuration) = ref.watch(
      settingsProvider.select(
        (s) => (
          s.libraryQualityLabelMode,
          s.albumTrackTime != AlbumTrackTime.hidden,
        ),
      ),
    );
    final tracks = _sortedTracksCache;
    updateAlbumRows(tracks, _sortKey);

    if (tracks.isEmpty && !_loadingTracks && _loadError == null) {
      return Scaffold(
        appBar: DesktopTopRowBar(bar: AppBar(title: Text(widget.albumName))),
        body: Center(child: Text(context.l10n.noTracksFoundForAlbum)),
      );
    }

    final showRelated = !_loadingTracks && !showsSelectionBar;
    // A complete album keeps its rows when the tag check returns null.
    final gap = switch (_albumId) {
      final album? => ref.watch(
        libraryAlbumGapProvider(album).select((result) => result.value),
      ),
      _ => null,
    };

    final scaffold = CollectionScaffold(
      scrollController: scrollController,
      isSelectionMode: showsSelectionBar,
      onExitSelectionMode: exitSelectionMode,
      appBar: _buildAppBar(context, colorScheme, qualityLabelMode, coverPath),
      slivers: [
        if (_loadError != null)
          SliverToBoxAdapter(
            child: Center(
              child: ExpressiveButton(
                text: true,
                onPressed: () => setState(() {
                  _loadTracks();
                }),
                icon: const Icon(Icons.refresh),
                child: Text(context.l10n.dialogRetry),
              ),
            ),
          )
        else ...[
          // Loaded songs fade in once over the skeleton's place where their
          // rows do not stagger in: the desktop table, and phone rows that
          // load after the page opens.
          LoadedSliverFadeIn(
            key: const ValueKey('local-album-tracks'),
            loading: _loadingTracks,
            enabled: isDesktopPlatform || widget.loadTracks != null,
            sliver: _loadingTracks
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
                    order: _trackOrder,
                    id: (track) => track.id,
                    discNumber: (track) => track.discNumber,
                    animate: widget.loadTracks == null,
                    itemBuilder: (context, track, index) => buildAlbumTile(
                      tracks,
                      index,
                      title: track.trackName,
                      artist: track.artistName,
                      number: track.trackNumber,
                      format: track.format,
                      duration: track.duration,
                    ),
                  ),
          ),
          if (!_loadingTracks)
            CollectionEndSliver(
              key: ValueKey((widget.albumName, widget.artistName)),
              builder: (context) => [
                if (showRelated) AlbumMissingSongsSliver(gap: gap),
                if (context.isMornye)
                  buildTrackListFooter(
                    context,
                    colorScheme,
                    albumActions.tracks,
                    albumLayout: true,
                  ),
                if (showRelated) ...[
                  CollectionSuggestionsSliver(
                    albumLayout: true,
                    collectionKey:
                        'local-album:${widget.artistName}:${widget.albumName}',
                    tracks: [
                      for (final item in tracks)
                        Track(
                          id: item.id,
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
              ],
            ),
        ],
      ],
      selectionBarBuilder: showsSelectionBar
          ? albumSelectionBar(
              tracks,
              flacEligibleCount: () =>
                  _selectedFlacEligibleItems(tracks).length,
              onQueueFlac: () => _queueSelectedAsFlac(tracks),
            )
          : null,
    );
    return DesktopListScope(
      onSelectAll: tracks.isEmpty ? null : () => selectAll(slideSelectIds),
      onClearSelection: isSelectionMode ? exitSelectionMode : null,
      onDelete: isSelectionMode ? () => deleteAlbumSelection(tracks) : null,
      onActivate: () {
        final anchor = tracks
            .where((track) => track.id == selectionAnchorId)
            .firstOrNull;
        if (anchor != null) _openFile(anchor);
      },
      child: scaffold,
    );
  }

  Widget _buildAppBar(
    BuildContext context,
    ColorScheme colorScheme,
    String qualityLabelMode,
    String? coverPath,
  ) {
    final expandedHeight = calculateExpandedHeight(context);
    // Only a found cover changes the header, not the lookup finishing.
    final motion = context.isMornye && !MediaQuery.disableAnimationsOf(context)
        ? ref.watch(
            songMotionArtworkProvider((
              album: widget.albumName,
              artist:
                  _sortedTracksCache.firstOrNull?.artistName ??
                  widget.artistName,
              source: _sortedTracksCache.firstOrNull?.filePath ?? '',
            )).select((lookup) => lookup.value),
          )
        : null;
    // The album's menu rows, built when a menu opens.
    List<List<ContextMenuAction>> menuGroups({bool play = true}) => [
      ..._withArtworkActions(
        libraryTrackMenuGroups(
          context,
          ref,
          items: albumActions.items,
          onPlay: play ? _playAll : null,
          playlistName: albumActions.playlistName,
        ),
        hasCover: coverPath != null,
        hasMotion:
            motion != null ||
            !context.isMornye ||
            MediaQuery.disableAnimationsOf(context),
      ),
      albumGapMenuActions(context, ref, _gap),
    ];

    final cacheWidth = detailHeaderCoverCacheWidth(context);
    final bgCacheWidth = !context.isMornye
        ? metadataBackdropCacheExtent(context)
        : cacheWidth;
    Widget buildBackground() => coverPath != null
        ? LocalOrNetworkCoverImage(
            url: coverPath,
            localCacheWidth: bgCacheWidth,
            placeholder: (_) => Container(color: colorScheme.surface),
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
      coverPath,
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
      paletteSource: coverPath,
      blurAndScrimBackground: coverPath != null,
      coverBuilder: (context, coverSize) => coverPath != null
          ? CoverViewerTap(
              cover: coverPath,
              songFile: _sortedTracksCache.firstOrNull?.filePath,
              title: widget.albumName,
              artist: widget.artistName,
              child: Image.file(
                File(coverPath),
                fit: BoxFit.cover,
                width: coverSize,
                height: coverSize,
                cacheWidth: cacheWidth,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Container(
                  color: colorScheme.surfaceContainerHighest,
                  child: Icon(
                    Icons.album,
                    size: 48,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          : Container(
              color: colorScheme.surfaceContainerHighest,
              child: Icon(
                Icons.album,
                size: 48,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
      subtitle: libraryAlbumSubtitle(context, widget.artistName),
      meta: libraryAlbumDetailsMeta(
        context,
        albumActions.details(qualityLabelMode),
        countLabel: context.l10n.queueTrackCount(_sortedTracksCache.length),
      ),
      appBarActions: [
        albumActions.toolbar(
          context,
          (transfers) => [...menuGroups(play: false), transfers],
        ),
      ],
      actions: Consumer(
        builder: (context, ref, _) {
          final isCurrent = ref.watch(
            currentMediaItemProvider.select(
              (state) =>
                  _playbackRows.contains(_sortedTracksCache, state.value),
            ),
          );
          final isPlaying = isCurrent && ref.watch(playbackPlayingProvider);
          return AlbumPlayActions(
            isPlaying: isPlaying,
            playLabel: isPlaying
                ? context.l10n.actionPause
                : context.l10n.tooltipPlay,
            shuffleTooltip: context.l10n.actionShuffle,
            onPlay: isCurrent
                ? () => ref
                      .read(musicPlayerControllerProvider)
                      .togglePlayPause(isPlaying)
                : _playAll,
            onShuffle: _shuffleAll,
            showShuffle: ref.watch(playerUiEnabledProvider),
            onAddToPlaylist: () => showAddTracksToPlaylistSheet(
              Navigator.of(context, rootNavigator: true).context,
              ref,
              albumActions.tracks,
              playlistNamePrefill: albumActions.playlistName,
            ),
          );
        },
      ),
      moreMenu: menuGroups,
    );
  }

  /// The album's key and what Find Missing Artwork found for it. Null for
  /// songs from a network connection, which keep their server's covers.
  ({String albumKey, AlbumArtworkRecord? record})? _albumArtwork() {
    final path = _artworkLookupPath;
    if (path == null) return null;
    return ref.read(libraryAlbumArtworkForSongProvider(path)).value;
  }

  String? get _artworkLookupPath {
    final path = _sortedTracksCache.firstOrNull?.filePath;
    return path == null || path.startsWith('network://') ? null : path;
  }

  /// The cover Find Missing Artwork found. A lookup that finds none does not
  /// build the page again.
  String? _foundCover() {
    final path = _artworkLookupPath;
    if (path == null) return null;
    return ref.watch(
      libraryAlbumArtworkForSongProvider(
        path,
      ).select((artwork) => artwork.value?.record?.coverFile),
    );
  }

  /// [groups] with Find Artwork, while the album lacks a cover or an
  /// animated cover it could show, and Remove Found Artwork, once something
  /// was found. They go before a last group of destructive actions.
  List<List<ContextMenuAction>> _withArtworkActions(
    List<List<ContextMenuAction>> groups, {
    required bool hasCover,
    required bool hasMotion,
  }) {
    final artwork = _albumArtwork();
    if (artwork == null) return groups;
    final record = artwork.record;
    final busy = ref.read(libraryAlbumArtworkProvider).running;
    final wantsMotion =
        !hasMotion && ref.read(settingsProvider).motionArtworkEnabled;
    final actions = [
      if (!hasCover || wantsMotion)
        ContextMenuAction(
          icon: Icons.image_search_outlined,
          label: context.l10n.albumFindArtwork,
          onSelected: busy
              ? null
              : () => _findArtwork(artwork.albumKey, motion: wantsMotion),
        ),
      if (record?.coverFile != null || record?.motionSaved == true)
        ContextMenuAction(
          icon: Icons.hide_image_outlined,
          label: context.l10n.albumRemoveFoundArtwork,
          onSelected: busy ? null : () => _removeFoundArtwork(artwork.albumKey),
        ),
    ];
    if (actions.isEmpty) return groups;
    final destructiveLast =
        groups.isNotEmpty && groups.last.every((action) => action.destructive);
    return [
      ...destructiveLast ? groups.take(groups.length - 1) : groups,
      actions,
      if (destructiveLast) groups.last,
    ];
  }

  Future<void> _findArtwork(String albumKey, {required bool motion}) async {
    final artwork = ref.read(libraryAlbumArtworkProvider.notifier);
    final l10n = context.l10n;
    if (!artwork.canLookUp()) {
      showAppSnackBar(
        context,
        content: Text(l10n.libraryFindArtworkNoProvider),
      );
      return;
    }
    // The lookup can take a while and the closed menu shows nothing of it.
    showAppSnackBar(
      context,
      content: Row(
        children: [
          const AppLoadingIndicator(size: 16, strokeWidth: 2),
          SizedBox(width: context.tokens.gapMd),
          Expanded(child: Text(l10n.libraryFindArtworkRunning)),
        ],
      ),
      duration: const Duration(seconds: 30),
    );
    try {
      final summary = await artwork.findForAlbum(albumKey, motion: motion);
      if (!mounted) return;
      if (summary == null) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        return;
      }
      final found =
          summary.covers > 0 || summary.motion > 0 || summary.failed > 0;
      showAppSnackBar(
        context,
        content: Text(
          found
              ? l10n.libraryFindArtworkResult(
                  summary.covers,
                  summary.motion,
                  summary.failed,
                )
              : l10n.albumFindArtworkNotFound,
        ),
      );
      if (summary.songs > 0) _loadTracks();
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(l10n.snackbarError(context.friendlyError(error))),
      );
    }
  }

  Future<void> _removeFoundArtwork(String albumKey) async {
    final l10n = context.l10n;
    await ref
        .read(libraryAlbumArtworkProvider.notifier)
        .removeForAlbum(albumKey);
    if (!mounted) return;
    showAppSnackBar(context, content: Text(l10n.albumRemoveFoundArtworkDone));
    _loadTracks();
  }

  AlbumTrackSortKey get _sortKey =>
      (album: widget.albumName, artist: widget.artistName);

  Future<void> _playAll() async {
    final tracks = _sortedTracksCache;
    if (tracks.isEmpty) return;
    await ref.read(musicPlayerControllerProvider).setShuffle(false);
    await _openFile(tracks.first);
  }

  Future<void> _shuffleAll() async {
    final refuses = _refusesCueTracks;
    final tracks = _sortedTracksCache
        .where((t) => !refuses || !isCueVirtualPath(t.filePath))
        .toList();
    if (tracks.isEmpty) return;
    await ref.read(musicPlayerControllerProvider).setShuffle(true);
    await _openFile(tracks[Random().nextInt(tracks.length)]);
  }

  List<LocalLibraryItem> _selectedFlacEligibleItems(
    List<LocalLibraryItem> allTracks,
  ) {
    return selectedAlbumTracks(allTracks)
        .where(LocalTrackRedownloadService.isFlacUpgradeEligible)
        .toList(growable: false);
  }

  Future<void> _queueSelectedAsFlac(List<LocalLibraryItem> allTracks) =>
      queueLocalTracksAsFlac(
        context,
        ref,
        _selectedFlacEligibleItems(allTracks),
        isActive: () => mounted,
        onComplete: exitSelectionMode,
      );

  @override
  Future<void> reEnrichAlbumSelection(
    List<LocalLibraryItem> allTracks,
    ReEnrichTask task,
  ) async {
    await reEnrichLocalTracks(
      context,
      ref,
      selectedAlbumTracks(allTracks).toList(),
      task: task,
      isActive: () => mounted,
      onSelectionHide: () async {
        setState(() => isSelectionMode = false);
        // Allow the selection bar's 250 ms slide-out to finish.
        await Future<void>.delayed(const Duration(milliseconds: 300));
      },
      onSelectionRestore: () => setState(() => isSelectionMode = true),
      onComplete: exitSelectionMode,
    );
  }
}
