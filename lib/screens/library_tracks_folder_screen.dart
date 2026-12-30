import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_link_transfer_actions.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart'
    show lovedMenuAction;
import 'package:mornye/widgets/desktop/track_list_table.dart';
import 'package:mornye/widgets/desktop/track_table.dart' show TrackTableLayout;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/home_pin_action.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_sliver_header.dart' show SidebarRootPage;
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/services/file_export.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/album_track_tile.dart'
    show AlbumRowMoreButton, AlbumTrackPlayButton, showAlbumRowMenu;
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/song_share_sheet.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/track_artwork_thumbnail.dart';
import 'package:mornye/services/track_artwork_folder.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/m3u_playlist_service.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/track_file_resolver.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/collection_playback_provider.dart';
import 'package:mornye/providers/collection_track_files_provider.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/providers/deleted_library_files.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/playing_playlist_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/wishlist_owned_provider.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/utils/string_utils.dart' show formatClock;
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/controllers/confirm_and_delete_tracks.dart';
import 'package:mornye/controllers/library_tracks_folder_data.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/widgets/collection_find.dart';
import 'package:mornye/widgets/collection_hero/collection_collage.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/cover_collage.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_hero/song_columns.dart';
import 'package:mornye/widgets/collection_queue_actions.dart';
import 'package:mornye/widgets/collection_reorder_sliver.dart';
import 'package:mornye/widgets/motion/arriving_row.dart' show moveListRows;
import 'package:mornye/widgets/motion/leaving_rows.dart';
import 'package:mornye/widgets/collection_track_sort_button.dart';
import 'package:mornye/widgets/discard_changes_dialog.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/destructive_selection_button.dart';
import 'package:mornye/widgets/in_library_badge.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/link/link_keep_actions.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/late_part.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/preview_button.dart';
import 'package:mornye/widgets/collection_suggestions_section.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/track_detail_actions.dart';
import 'package:mornye/services/playable_media.dart';

export 'package:mornye/models/library_collections.dart'
    show LibraryTracksFolderMode;

String? _resolveRawCoverUrl(Track track) =>
    LocalLibraryCoverRequest.of(track).cover;

class LibraryTracksFolderScreen extends ConsumerStatefulWidget {
  final LibraryTracksFolderMode mode;
  final String? playlistId;

  const LibraryTracksFolderScreen({
    super.key,
    required this.mode,
    this.playlistId,
  });

  @override
  ConsumerState<LibraryTracksFolderScreen> createState() =>
      _LibraryTracksFolderScreenState();
}

class _LibraryTracksFolderScreenState
    extends ConsumerState<LibraryTracksFolderScreen>
    with
        SelectionModeMixin<LibraryTracksFolderScreen>,
        CollapsingHeaderScrollMixin<LibraryTracksFolderScreen> {
  UserPlaylistCollection? playlist;

  /// The playlist as it was last read with its songs.
  UserPlaylistCollection? _readPlaylist;
  late final _folderData = LibraryTracksFolderData(ref);
  final _backdrop = CollectionBackdrop();

  /// Whether the header shows the centered cover of a Mornye phone.
  bool _centeredCover = false;

  /// The wide header's covers, for the track list they were picked from.
  List<Track>? _collagedFrom;
  List<Track> _collagePicks = const [];
  Track? _collageLead;
  String? _collageTint;
  String? _firstCover;

  @override
  double get titleRevealOffset => _centeredCover
      ? mornyeCenteredTitleOffset(context)
      : super.titleRevealOffset;

  /// Songs just removed, kept on screen while their rows close up.
  final _leavingRows = LeavingRows<String>();

  /// Find narrows the rows; the header, Play and lookups keep every song.
  final _find = CollectionTrackFind();

  /// Whether the songs came after the page had opened: they fade in as one.
  bool _loadedLate = false;

  List<CollectionTrackEntry>? _orderDraft;
  List<String> _orderBefore = const [];
  bool _savingOrder = false;
  bool _draggingOrder = false;
  bool _confirmingDiscard = false;
  bool _trackActionInProgress = false;

  /// The songs in their saved order, which Edit order and the M3U export
  /// use whatever sort the page shows.
  List<CollectionTrackEntry> _savedEntries = const [];
  List<CollectionTrackEntry>? _sortedFrom;
  CollectionTrackSort? _sortedBy;
  List<CollectionTrackEntry> _sorted = const [];

  String get _sortKey => switch (widget.mode) {
    LibraryTracksFolderMode.wishlist => 'wishlist',
    LibraryTracksFolderMode.loved => 'loved',
    LibraryTracksFolderMode.playlist => playlistTrackSortKey(
      widget.playlistId ?? '',
    ),
  };

  /// Remove names the list it takes songs off.
  String get _removeLabel => switch (widget.mode) {
    LibraryTracksFolderMode.wishlist =>
      context.l10n.trackOptionRemoveFromWishlist,
    LibraryTracksFolderMode.loved => context.l10n.trackOptionRemoveFromLoved,
    LibraryTracksFolderMode.playlist =>
      context.l10n.collectionRemoveFromPlaylist,
  };

  /// [entries] in the page's sort, the same list until either changes.
  List<CollectionTrackEntry> _sortedEntries(
    List<CollectionTrackEntry> entries,
    CollectionTrackSort sort,
  ) {
    if (!identical(entries, _sortedFrom) || sort != _sortedBy) {
      _sortedFrom = entries;
      _sortedBy = sort;
      _sorted = sortCollectionEntries(entries, sort);
    }
    return _sorted;
  }

  bool get _editingOrder => _orderDraft != null;
  bool get _orderChanged =>
      _orderDraft?.indexed.any(
        (item) => item.$2.key != _orderBefore[item.$1],
      ) ??
      false;

  void _editOrder(List<CollectionTrackEntry> entries) {
    exitSelectionMode();
    _find.close();
    setState(() {
      _orderDraft = [...entries];
      _orderBefore = [for (final entry in entries) entry.key];
      _draggingOrder = false;
    });
  }

  Future<void> _cancelOrder() async {
    if (_savingOrder || _confirmingDiscard) return;
    _confirmingDiscard = true;
    try {
      if (_orderChanged && !await showDiscardChangesDialog(context)) return;
      if (mounted) {
        setState(() {
          _orderDraft = null;
          _draggingOrder = false;
        });
      }
    } finally {
      _confirmingDiscard = false;
    }
  }

  Future<void> _saveOrder() async {
    final draft = _orderDraft;
    if (draft == null || _savingOrder || _draggingOrder) return;
    setState(() => _savingOrder = true);
    try {
      final keys = [for (final entry in draft) entry.key];
      final notifier = ref.read(libraryCollectionsProvider.notifier);
      final saved = widget.mode == LibraryTracksFolderMode.playlist
          ? await notifier.reorderPlaylistTracks(widget.playlistId!, keys)
          : await notifier.reorderSavedTracks(widget.mode, keys);
      if (!mounted) return;
      // The page shows the order that was just saved.
      ref
          .read(collectionTrackSortsProvider.notifier)
          .setSort(_sortKey, CollectionTrackSort.custom);
      setState(() => _orderDraft = null);
      showAppSnackBar(
        context,
        content: Text(
          saved
              ? context.l10n.collectionOrderSaved
              : context.l10n.collectionOrderChanged,
        ),
      );
    } on Object {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.collectionOrderSaveFailed),
        );
      }
    } finally {
      if (mounted) setState(() => _savingOrder = false);
    }
  }

  /// Why the playlist's songs could not be read; null while none failed.
  Object? _playlistLoadError;

  @override
  void initState() {
    super.initState();
    TrackArtworkFolder.instance.addListener(_artworkFolderChanged);
    _find.addListener(_findChanged);
    if (widget.mode == LibraryTracksFolderMode.playlist &&
        widget.playlistId != null) {
      Future.microtask(_loadPlaylist);
    }
  }

  void _artworkFolderChanged() => setState(() {});

  void _findChanged() => setState(() {});

  /// A phone's Find bar takes the header's place, over the list's start.
  void _openFind() {
    if (scrollController.hasClients) scrollController.jumpTo(0);
    _find.open();
  }

  /// The header and every song come back, from the top.
  void _closeFind() {
    if (scrollController.hasClients) scrollController.jumpTo(0);
    _find.close();
  }

  @override
  void dispose() {
    TrackArtworkFolder.instance.removeListener(_artworkFolderChanged);
    _marked.clear();
    _find.dispose();
    super.dispose();
  }

  Future<void> _loadPlaylist() async {
    final playlistId = widget.playlistId;
    if (playlistId == null || !mounted) return;
    if (_playlistLoadError != null) {
      setState(() => _playlistLoadError = null);
    }
    try {
      await ref
          .read(libraryCollectionsProvider.notifier)
          .ensurePlaylistLoaded(playlistId);
    } catch (error) {
      if (mounted) setState(() => _playlistLoadError = error);
    }
  }

  Future<void> _transferSelected(List<PlayableMedia> media, int count) async {
    exitSelectionMode();
    await showDeviceTransfer(context, media, missing: count - media.length);
  }

  /// Exports the collection as an .m3u8. Tracks without a resolvable local
  /// file are skipped. SAF paths are relative to the download tree root.
  Future<void> _exportAsM3u8(
    BuildContext context,
    String title,
    List<CollectionTrackEntry> entries,
  ) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final tracks = entries.map((e) => e.track).toList(growable: false);
      final paths = await ref
          .read(playbackProvider.notifier)
          .resolveTrackFilePaths(tracks);

      final exportEntries = <M3uExportEntry>[];
      for (var i = 0; i < tracks.length; i++) {
        final path = paths[i];
        if (path == null || isCueVirtualPath(path)) continue;
        final entryPath = M3uPlaylistService.exportPathFor(path);
        if (entryPath == null) continue;
        exportEntries.add(M3uExportEntry(track: tracks[i], path: entryPath));
      }

      if (exportEntries.isEmpty) {
        if (!mounted) return;
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.collectionExportM3uNone)),
        );
        return;
      }

      final file = await M3uPlaylistService.writeExportEntries(
        title,
        exportEntries,
      );
      if (!mounted) return;
      final exported = await exportGeneratedFile(file, title);
      if (!mounted || !exported) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l10n.collectionExportM3uDone(exportEntries.length, tracks.length),
          ),
        ),
      );
    } catch (error, stack) {
      AppLogger('PlaylistExport').e('Failed to export M3U8', error, stack);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.collectionExportM3uFailed)),
      );
    }
  }

  IconData _modeIcon() {
    return switch (widget.mode) {
      LibraryTracksFolderMode.wishlist => Icons.bookmark,
      LibraryTracksFolderMode.loved => Icons.favorite,
      LibraryTracksFolderMode.playlist => Icons.queue_music,
    };
  }

  Future<void> _removeSelected() => _removeTracks(selectedIds.toSet());

  Future<void> _removeTracks(Set<String> keysToRemove) async {
    if (keysToRemove.isEmpty) return;

    final count = keysToRemove.length;
    final notifier = ref.read(libraryCollectionsProvider.notifier);

    switch (widget.mode) {
      case LibraryTracksFolderMode.wishlist:
        await notifier.removeWishlistTracks(keysToRemove);
        break;
      case LibraryTracksFolderMode.loved:
        await notifier.removeLovedTracks(keysToRemove);
        break;
      case LibraryTracksFolderMode.playlist:
        if (widget.playlistId != null) {
          await notifier.removeTracksFromPlaylist(
            widget.playlistId!,
            keysToRemove,
          );
        }
        break;
    }

    if (!mounted) return;
    exitSelectionMode();
    showAppSnackBar(
      context,
      content: Text(context.l10n.collectionRemovedTracks(count)),
    );
  }

  /// Takes the Wishlist songs that are in the Library off the list, on the
  /// person's word.
  Future<void> _removeOwned(Set<String> keys) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.wishlistRemoveOwnedTitle,
      message: context.l10n.wishlistRemoveOwnedMessage(keys.length),
      confirmLabel: context.l10n.dialogRemove,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final removed = await ref
        .read(libraryCollectionsProvider.notifier)
        .removeWishlistTracks(keys);
    if (!mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.collectionRemovedTracks(removed)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    List<CollectionTrackEntry> entries;

    switch (widget.mode) {
      case LibraryTracksFolderMode.wishlist:
        playlist = null;
        entries = ref.watch(
          libraryCollectionsProvider.select((state) => state.wishlist),
        );
        // More reads it when it opens; nothing on the page shows it.
        ref.listen(wishlistOwnedKeysProvider, (_, _) {});
        break;
      case LibraryTracksFolderMode.loved:
        playlist = null;
        entries = ref.watch(
          libraryCollectionsProvider.select((state) => state.loved),
        );
        break;
      case LibraryTracksFolderMode.playlist:
        final playlistId = widget.playlistId;
        playlist = playlistId == null
            ? null
            : ref.watch(
                libraryCollectionsProvider.select(
                  (state) => state.playlistById(playlistId),
                ),
              );
        // Mornye Link reads every collection again, without the songs of the
        // playlists. The page keeps the ones it shows until they are back.
        if (playlist?.tracksLoaded ?? true) {
          _readPlaylist = playlist;
        } else if (_readPlaylist case final read?) {
          playlist = read;
        }
        if (playlistId != null) {
          ref.listen(
            libraryCollectionsProvider.select(
              (state) => state.playlistById(playlistId)?.tracksLoaded,
            ),
            (before, loaded) {
              if (before == true && loaded == false) _loadPlaylist();
            },
          );
        }
        entries = playlist?.tracks ?? const <CollectionTrackEntry>[];
        break;
    }
    // A playlist's songs are read when it first opens.
    final collectionsLoaded = ref.watch(
      libraryCollectionsProvider.select((state) => state.isLoaded),
    );
    final loadingPlaylist =
        _playlistLoadError == null &&
        switch (playlist) {
          final playlist? => !playlist.tracksLoaded && playlist.trackCount > 0,
          null =>
            widget.mode == LibraryTracksFolderMode.playlist &&
                !collectionsLoaded,
        };
    if (loadingPlaylist) _loadedLate = true;

    _savedEntries = entries;
    final sort = ref.watch(
      collectionTrackSortsProvider.select(
        (sorts) => sorts[_sortKey] ?? CollectionTrackSort.custom,
      ),
    );
    entries = _orderDraft ?? _sortedEntries(entries, sort);
    _folderData.update(entries);
    // Where each shown song stands in the whole list, while Find narrows it.
    final folderTracks = _folderData.tracks;
    if (_find.update(folderTracks, _folderData.ids, enabled: !_editingOrder)) {
      slideSelectIds = _find.ids;
      if (isSelectionMode) pruneSelection(_find.keys);
    }
    final findRows = _find.rows;
    final ids = _find.ids;

    final title = switch (widget.mode) {
      LibraryTracksFolderMode.wishlist => context.l10n.collectionWishlist,
      LibraryTracksFolderMode.loved => context.l10n.collectionLoved,
      LibraryTracksFolderMode.playlist =>
        playlist?.name ?? context.l10n.collectionPlaylist,
    };

    final emptyTitle = switch (widget.mode) {
      LibraryTracksFolderMode.wishlist =>
        context.l10n.collectionWishlistEmptyTitle,
      LibraryTracksFolderMode.loved => context.l10n.collectionLovedEmptyTitle,
      LibraryTracksFolderMode.playlist =>
        context.l10n.collectionPlaylistEmptyTitle,
    };

    // Names the song menu item that fills this page, as each style labels it.
    final emptySubtitle = switch (widget.mode) {
      LibraryTracksFolderMode.wishlist =>
        context.l10n.collectionWishlistEmptyHint(
          context.l10n.trackOptionAddToWishlist,
        ),
      LibraryTracksFolderMode.loved => context.l10n.collectionLovedEmptyHint(
        context.isMornye
            ? context.l10n.mornyeFavorite
            : context.l10n.trackOptionAddToLoved,
      ),
      LibraryTracksFolderMode.playlist =>
        context.l10n.collectionPlaylistEmptyHint(
          context.l10n.collectionAddToPlaylist,
        ),
    };
    final rowHistory = _editingOrder ? null : _folderData.historyForRows;
    // New words lay out their rows at once; a song removed while they stay
    // still closes up.
    final rowSlots = isDesktopPlatform
        ? ids
        : _leavingRows.slots(
            ids,
            immutable: true,
            animate: rowHistory != null && moveListRows(context),
            identity: (
              widget.mode,
              widget.playlistId,
              sort,
              findRows == null ? null : _find.query.terms.join(' '),
            ),
          );
    // A found song's place in the whole list, which it plays from.
    int whole(int index) => findRows?[index] ?? index;
    if (_find.isOpen) {
      // The header and the first rows keep their covers for the way back.
      ref.watch(localLibraryFirstCoverProvider(_folderData.coverRequest));
      for (final track in _collagePicks.followedBy(folderTracks.take(12))) {
        watchTrackCover(ref, track);
      }
    }
    // Under the find bar the rows have the page to themselves.
    final inset = _find.isOpen && !isDesktopPlatform
        ? wideListInset(context)
        : collectionListInset(context);
    final needsSongFiles =
        TrackArtworkFolder.instance.enabled ||
        (isDesktopPlatform && _folderData.needsDesktopCoverLookup);
    final artworkSources = needsSongFiles && folderTracks.isNotEmpty
        ? ref.watch(collectionArtworkSourcesProvider(folderTracks)).value
        : null;
    // A single lookup supplies covers missing from a desktop playlist.
    List<String?>? resolvedCovers;
    if (isDesktopPlatform &&
        !_editingOrder &&
        _folderData.needsDesktopCoverLookup) {
      resolvedCovers = ref
          .watch(localLibraryCoversProvider(_folderData.coverRequest))
          .maybeWhen(data: (covers) => covers, orElse: () => null);
    }
    if (!showsSelectionBar) _marked.clear();
    final scaffold = CollectionScaffold(
      scrollController: scrollController,
      isSelectionMode: showsSelectionBar,
      onExitSelectionMode: exitSelectionMode,
      rowsHoldPlayer: true,
      loading: loadingPlaylist,
      selectionBarBuilder: showsSelectionBar
          ? _selectionBarBuilder(context, colorScheme, ids)
          : null,
      appBar: _find.isOpen && !isDesktopPlatform
          ? CollectionFindBar(find: _find, title: title, onClose: _closeFind)
          : _buildAppBar(
              context,
              colorScheme,
              title,
              entries,
              playlist,
              count: loadingPlaylist
                  ? playlist?.trackCount ?? 0
                  : entries.length,
            ),
      slivers: [
        if (_editingOrder && isDesktopPlatform && context.isMornye)
          // A quiet note over the song covers, as the table's footer.
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                TrackTableLayout.titleStartFor(context) + inset,
                4,
                TrackTableLayout.libraryGutter + inset,
                10,
              ),
              child: Text(
                // No touch to hold on a computer.
                context.l10n.playlistEditOrderDescriptionPointer,
                style: TextStyle(
                  fontSize: 12,
                  height: 15 / 12,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else if (_editingOrder)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                connectedRunTitleInset + inset,
                16,
                connectedRunTitleInset + inset,
                12,
              ),
              child: Text(context.l10n.playlistEditOrderDescription),
            ),
          ),
        if (loadingPlaylist)
          LoadedSliverFadeIn(
            key: _songsKey,
            loading: true,
            sliver: SliverToBoxAdapter(
              child: TrackListSkeleton(
                itemCount: min(playlist?.trackCount ?? 8, 8),
              ),
            ),
          )
        else if (_playlistLoadError != null && entries.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(context.tokens.gapLg),
              child: ErrorCard(
                error: context.l10n.collectionPlaylistLoadError,
                colorScheme: colorScheme,
                onRetry: _loadPlaylist,
              ),
            ),
          )
        else if (entries.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: _modeIcon(),
              title: emptyTitle,
              message: emptySubtitle,
            ),
          )
        else if (ids.isEmpty)
          const CollectionFindNoMatch()
        else if (_editingOrder)
          CollectionReorderSliver(
            entries: entries,
            enabled: !_savingOrder,
            onDraggingChanged: (dragging) {
              if (mounted) setState(() => _draggingOrder = dragging);
            },
            onReorder: (oldIndex, newIndex) {
              if (_orderDraft == null || _savingOrder) return;
              setState(() {
                final next = [..._orderDraft!];
                next.insert(newIndex, next.removeAt(oldIndex));
                _orderDraft = next;
              });
            },
          )
        else if (isDesktopPlatform && rowHistory != null)
          _arrivedSongs(
            TrackListTable(
              tracks: _find.tracks,
              ids: ids,
              historyForRow: rowHistory,
              sourceIndexes: findRows,
              historyAnchorId: selectionAnchorId,
              selectedIds: selectedIds,
              onSelect: applyDesktopClick,
              onActivate: (index) => _activateEntry(
                folderTracks,
                ref.read(rowHistory(whole(index))),
                whole(index),
              ),
              onContextMenu: (index, position) => showSelectionMenu(
                ids[index],
                () => _showEntryMenu(
                  folderTracks,
                  ref.read(rowHistory(whole(index))),
                  whole(index),
                  position,
                ),
              ),
              showArtwork: true,
              showAlbum: true,
              showQuality: _find.showQuality,
              covers: _folderData.needsDesktopCoverLookup
                  ? _folderData.desktopCovers(resolvedCovers)
                  : null,
              artworkSources: artworkSources,
            ),
          )
        else if (rowHistory != null)
          _arrivedSongs(
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: inset).copyWith(
                top: _find.isOpen ? 0 : collectionSongsTopGap(context),
              ),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, slot) {
                    final key = rowSlots[slot];
                    // A song just removed closes up where it stood.
                    final index = _leavingRows.liveIndex(slot);
                    if (index == null) {
                      return LeavingRow.gone(
                        _leavingRows,
                        key,
                        onGone: () => setState(() => _leavingRows.gone(key)),
                      );
                    }
                    final trackIndex = whole(index);
                    final entry = entries[trackIndex];
                    final isSelected = selectedIds.contains(entry.key);
                    return LeavingRow.live(
                      _leavingRows,
                      key,
                      TrackCardSegment.at(
                        key: ValueKey(entry.key),
                        index: slot,
                        count: rowSlots.length,
                        child: slideSelectRow(
                          entry.key,
                          StaggeredListItem(
                            index: index,
                            // Found rows show at once, without the reveal.
                            animate: !_find.active && !_loadedLate,
                            child: _CollectionTrackTile(
                              entry: entry,
                              artworkSource: artworkSources?[trackIndex],
                              mode: widget.mode,
                              playlistId: widget.playlistId,
                              folderTracks: folderTracks,
                              trackIndex: trackIndex,
                              history: rowHistory(trackIndex),
                              isSelectionMode: isSelectionMode,
                              isSelected: isSelected,
                              onTap: isSelectionMode
                                  ? () => toggleSelection(entry.key)
                                  : null,
                              onLongPress: () => holdToSelect(entry.key),
                              onMore: context.isMornye && !isDesktopPlatform
                                  ? (button, isPlaying, play) => _showRowMenu(
                                      button,
                                      entry,
                                      isPlaying: isPlaying,
                                      onPlay: play,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      slot: slot,
                    );
                  },
                  childCount: rowSlots.length,
                  // By song, so the rows after one that closes keep their
                  // state instead of being built again a place up.
                  findChildIndexCallback: materialRefreshedLayout(context)
                      ? (key) => _leavingRows.slotOf(rowSlots, key)
                      : null,
                ),
              ),
            ),
          ),
        LateSliver(
          sliver: switch (playlist) {
            final playlist?
                when playlist.tracks.isNotEmpty &&
                    !showsSelectionBar &&
                    !_editingOrder &&
                    !_find.active =>
              CollectionEndSliver(
                key: ValueKey(playlist.id),
                builder: (context) => [
                  CollectionSuggestionsSliver(
                    collectionKey: 'playlist:${playlist.id}',
                    // The newest additions say most about where it goes.
                    tracks: _folderData.newestFirstTracks,
                    playlistId: playlist.id,
                  ),
                ],
              ),
            _ => null,
          },
        ),
      ],
    );
    return PopScope(
      canPop: !_editingOrder && !_find.isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_editingOrder) {
          _cancelOrder();
        } else if (_find.isOpen && !isSelectionMode) {
          // Registered before the scaffold's, so a selection ends first.
          _closeFind();
        }
      },
      child: DesktopListScope(
        onSelectAll: ids.isEmpty || _editingOrder ? null : () => selectAll(ids),
        onClearSelection: _editingOrder
            ? _cancelOrder
            : isSelectionMode
            ? exitSelectionMode
            : null,
        onDelete: isSelectionMode ? _removeSelected : null,
        onActivate: () {
          if (!isDesktopPlatform || rowHistory == null) return;
          final index = _folderData.indexOf(selectionAnchorId);
          if (index != null) {
            _activateEntry(folderTracks, ref.read(rowHistory(index)), index);
          }
        },
        child: scaffold,
      ),
    );
  }

  static const _songsKey = ValueKey('collection-songs');
  static const _coverFade = AppMotionSpec(
    Duration(milliseconds: 150),
    Curves.easeOut,
  );

  /// The songs, faded in over their skeleton where the page showed one.
  Widget _arrivedSongs(Widget sliver) => _loadedLate
      ? LoadedSliverFadeIn(key: _songsKey, loading: false, sliver: sliver)
      : sliver;

  /// Double click and Enter on a desktop row: plays a track that has a file
  /// (a download or a Local Library song), downloads a wishlist one, and
  /// otherwise opens what the mobile row opens.
  Future<void> _activateEntry(
    List<Track> tracks,
    bool inHistory,
    int index,
  ) async {
    final track = tracks[index];
    if (inHistory) {
      await _playFrom(tracks, index);
    } else if (widget.mode == LibraryTracksFolderMode.wishlist) {
      downloadSingleTrack(context, ref, track);
    } else if (await _hasFile(track)) {
      if (mounted) await _playFrom(tracks, index);
    } else if (mounted) {
      await _openCollectionTrack(context, ref, track);
    }
  }

  /// Whether [track] can play from a file: the history flags of a row do
  /// not know a song that is only in the Local Library.
  Future<bool> _hasFile(Track track) async {
    try {
      final files = await ref.read(
        collectionTrackFilesProvider(
          CollectionTrackFilesRequest([track]),
        ).future,
      );
      return files.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _playFrom(List<Track> tracks, int index) async {
    try {
      await _playList(ref, widget.playlistId, tracks, index);
    } catch (error) {
      if (mounted) showCannotOpenFileSnackBar(context, error);
    }
  }

  late final _marked = MarkedSongs(
    find: (tracks, isCancelled) =>
        findMarkedSongFiles(ref, tracks, isCancelled),
    onFound: () {
      if (mounted) setState(() {});
    },
  );

  /// Runs [action] with the files of [tracks], the marked songs, once all of
  /// them are found.
  Future<void> _withFiles(
    List<Track> tracks,
    FutureOr<void> Function(List<PlayableMedia> files) action,
  ) async {
    if (!await _marked.settle(tracks) || !mounted) return;
    await action(_marked.mediaOf(tracks));
  }

  CollectionTrackFilesRequest get _selectedTrackFiles =>
      CollectionTrackFilesRequest(_folderData.selectedTracks(selectedIds));

  Future<void> _downloadSelected(List<Track> tracks) =>
      _downloadAll(tracks, onQueued: exitSelectionMode);

  Future<void> _addSelectedToPlaylist(List<Track> tracks) =>
      showAddTracksToPlaylistSheet(context, ref, tracks);

  Future<void> _queueSelectedAsFlac(List<LocalLibraryItem> items) =>
      queueLocalTracksAsFlac(
        context,
        ref,
        items,
        isActive: () => mounted,
        onComplete: exitSelectionMode,
      );

  Future<void> _playSelectedFiles(
    List<PlayableMedia> media, {
    bool? playNext,
  }) async {
    if (media.isEmpty || _trackActionInProgress) return;
    setState(() => _trackActionInProgress = true);
    try {
      if (playNext == null) {
        await ref
            .read(playbackProvider.notifier)
            .playMediaQueue(
              media,
              startIndex: 0,
              externalPath: media.first.source,
            );
      } else {
        await ref
            .read(musicPlayerControllerProvider)
            .enqueueMedia(media, playNext: playNext);
      }
      if (mounted) exitSelectionMode();
    } catch (error) {
      if (mounted) showCannotOpenFileSnackBar(context, error);
    } finally {
      if (mounted) setState(() => _trackActionInProgress = false);
    }
  }

  Set<String> _localPaths(List<PlayableMedia> media) => {
    for (final item in media)
      if (!item.isNetwork && !isCueVirtualPath(item.source)) item.source,
  };

  Future<void> _deleteSelectedFiles(Set<String> paths) async {
    if (paths.isEmpty || _trackActionInProgress) return;
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _trackActionInProgress = true);
    try {
      await confirmAndDeleteTracks(
        context: context,
        ids: paths.toList(),
        message: context.l10n.collectionDeleteFilesMessage(paths.length),
        deleteItem: deleteFile,
        persistDeletedItems: (deleted) =>
            removeDeletedLibraryFileEntries(container, deleted),
        onExitSelectionMode: () {
          if (mounted) exitSelectionMode();
        },
      );
    } catch (error) {
      if (mounted) showCannotOpenFileSnackBar(context, error);
    } finally {
      if (mounted) setState(() => _trackActionInProgress = false);
    }
  }

  /// The menu under the More glyph of a row on a Mornye phone or tablet,
  /// where a hold selects.
  Future<void> _showRowMenu(
    BuildContext button,
    CollectionTrackEntry entry, {
    required bool isPlaying,
    required VoidCallback onPlay,
  }) async {
    final track = entry.track;
    final media = await ref
        .read(
          collectionTrackFilesProvider(
            CollectionTrackFilesRequest([track]),
          ).future,
        )
        .catchError((Object _) => <PlayableMedia>[]);
    if (!mounted || !button.mounted) return;
    final l10n = context.l10n;
    final canQueue = media.isNotEmpty && ref.read(playerUiEnabledProvider);
    showAlbumRowMenu(
      button,
      isPlaying: isPlaying,
      onPlay: onPlay,
      groups: [
        [
          if (canQueue)
            for (final next in [true, false])
              ContextMenuAction(
                icon: next ? Icons.playlist_play : Icons.queue_music,
                label: next ? l10n.trackPlayNext : l10n.trackAddToQueue,
                kind: next ? MenuKind.playNext : MenuKind.addToQueue,
                onSelected: () => _playSelectedFiles(media, playNext: next),
              ),
        ],
        [
          ContextMenuAction(
            icon: Icons.playlist_add,
            label: l10n.collectionAddToPlaylist,
            kind: MenuKind.addToPlaylist,
            onSelected: () => _addSelectedToPlaylist([track]),
          ),
          ContextMenuAction(
            icon: Icons.info_outline,
            label: l10n.desktopMenuShowDetails,
            onSelected: () => _openCollectionTrack(context, ref, track),
          ),
        ],
        [
          ContextMenuAction(
            icon: Icons.remove_circle_outline,
            label: _removeLabel,
            destructive: true,
            onSelected: () => _removeTracks({entry.key}),
          ),
        ],
      ],
    );
  }

  /// The right-click menu of a desktop row: the selection bar's actions for
  /// the selection the row joins, after the row's own Play and details, which
  /// end the selection.
  Future<bool> _showEntryMenu(
    List<Track> tracks,
    bool inHistory,
    int index,
    Offset position,
  ) async {
    final l10n = context.l10n;
    final count = selectedIds.length;
    final request = _selectedTrackFiles;
    final flacCandidates = ref
        .read(collectionTrackFlacCandidatesProvider(request).future)
        .catchError((Object _) => <LocalLibraryItem>[]);
    final media = await ref
        .read(collectionTrackFilesProvider(request).future)
        .catchError((Object _) => <PlayableMedia>[]);
    final flacEligible = await flacCandidates;
    final canPlay = inHistory || await _hasFile(tracks[index]);
    if (!mounted || request != _selectedTrackFiles) return false;
    final showPlayer = ref.read(playerUiEnabledProvider);
    final paths = _localPaths(media);
    // How many of the songs there are to download.
    final missing = switch (widget.mode) {
      LibraryTracksFolderMode.wishlist => count,
      _ when count == 1 => canPlay ? 0 : 1,
      _ => count - media.length,
    };
    final groups = <List<ContextMenuAction>>[
      [
        if (canPlay)
          ContextMenuAction(
            icon: Icons.play_arrow,
            label: l10n.tooltipPlay,
            kind: MenuKind.play,
            onSelected: () {
              exitSelectionMode();
              _playFrom(tracks, index);
            },
          ),
        // Without a file it would start the download instead.
        if (count == 1 && canPlay)
          ContextMenuAction(
            icon: Icons.info_outline,
            label: l10n.desktopMenuShowDetails,
            onSelected: () {
              exitSelectionMode();
              _openCollectionTrack(context, ref, tracks[index]);
            },
          ),
      ],
      [
        if (flacEligible.isNotEmpty)
          ContextMenuAction(
            icon: Icons.download_for_offline_outlined,
            label: '${l10n.queueFlacAction} (${flacEligible.length})',
            kind: MenuKind.tool,
            onSelected: () => _queueSelectedAsFlac(flacEligible),
          ),
        if (showPlayer && media.isNotEmpty)
          for (final next in [true, false])
            ContextMenuAction(
              icon: next ? Icons.playlist_play : Icons.queue_music,
              label: next ? l10n.trackPlayNext : l10n.trackAddToQueue,
              kind: next ? MenuKind.playNext : MenuKind.addToQueue,
              onSelected: () => _playSelectedFiles(media, playNext: next),
            ),
        if (missing > 0)
          ContextMenuAction(
            icon: Icons.download,
            label: '${l10n.settingsDownload} ($missing)',
            kind: MenuKind.download,
            onSelected: () => _downloadSelected(request.tracks),
          ),
        if (deviceTransferSupported && paths.isNotEmpty)
          ContextMenuAction(
            icon: Icons.usb_rounded,
            label: l10n.deviceTransfer,
            kind: MenuKind.send,
            onSelected: () => _transferSelected(media, count),
          ),
        ContextMenuAction(
          icon: Icons.playlist_add,
          label: '${l10n.collectionAddToPlaylist} ($count)',
          kind: MenuKind.addToPlaylist,
          onSelected: () => _addSelectedToPlaylist(request.tracks),
        ),
        if (widget.mode != LibraryTracksFolderMode.loved)
          lovedMenuAction(
            context,
            ref,
            request.tracks,
            onDone: exitSelectionMode,
          ),
      ],
      if (widget.mode != LibraryTracksFolderMode.wishlist)
        desktopLinkTransferTrackActions(
          context,
          ref,
          request.tracks,
          onDone: exitSelectionMode,
        ),
      [
        ContextMenuAction(
          icon: Icons.remove_circle_outline,
          label: '$_removeLabel ($count)',
          destructive: true,
          onSelected: _removeSelected,
        ),
        if (paths.isNotEmpty)
          ContextMenuAction(
            icon: Icons.delete_outline,
            label: l10n.selectionDeleteTracksCount(paths.length),
            kind: MenuKind.asks,
            destructive: true,
            onSelected: () => _deleteSelectedFiles(paths),
          ),
      ],
    ];
    // Sync may have removed or replaced a song while the menu was open.
    // The menu and its resolved files belong to the same selection.
    final only = count == 1 ? request.tracks.first : null;
    return showContextMenu(
      context,
      position: position,
      subject: MenuSubject(
        title: only?.name ?? l10n.queueTrackCount(count),
        subtitle:
            only?.artistName ??
            {
              for (final track in request.tracks) track.artistName,
            }.take(3).join(', '),
        note: only?.albumName,
        art: only?.coverUrl,
        arts: only != null
            ? const []
            : {
                for (final track in request.tracks) ?track.coverUrl,
              }.take(3).toList(),
        icon: only == null ? Icons.library_music_outlined : Icons.music_note,
      ),
      groups: [
        for (final group in groups)
          [
            for (final action in group)
              action.when(() => mounted && request == _selectedTrackFiles),
          ],
      ],
    );
  }

  CollectionSelectionBarBuilder _selectionBarBuilder(
    BuildContext context,
    ColorScheme colorScheme,
    List<String> ids,
  ) {
    final selectedCount = selectedIds.length;
    final isWishlist = widget.mode == LibraryTracksFolderMode.wishlist;
    final tracks = _folderData.selectedTracks(selectedIds).toList();
    ref.listen(localLibraryIndexRevisionProvider, (_, _) {
      _marked
        ..refresh()
        ..want(tracks);
    });
    _marked.want(tracks);
    final files = _marked.mediaOf(tracks);
    final flacEligible = _marked.flacOf(tracks);
    final showPlayer = ref.watch(playerUiEnabledProvider);
    final paths = _localPaths(files);
    final localCount = paths.length;
    final canPlay = files.isNotEmpty && !_trackActionInProgress;
    final deleteLabel = context.l10n.selectionDeleteTracksCount(localCount);

    return (bottomPadding) => buildSelectionBar(
      ids: ids,
      bottomPadding: bottomPadding,
      children: [
        SelectionActionGrid(
          children: [
            if (flacEligible.isNotEmpty)
              SelectionActionButton(
                id: SelectionActionId.flacUpgrade,
                icon: Icons.download_for_offline_outlined,
                label:
                    '${context.l10n.queueFlacAction} (${flacEligible.length})',
                onPressed: _trackActionInProgress
                    ? null
                    : () => _withFiles(
                        tracks,
                        (_) => _queueSelectedAsFlac(_marked.flacOf(tracks)),
                      ),
                colorScheme: colorScheme,
              ),
            SelectionActionButton(
              id: SelectionActionId.play,
              icon: Icons.play_arrow,
              label: context.l10n.tooltipPlay,
              onPressed: canPlay
                  ? () => _withFiles(tracks, _playSelectedFiles)
                  : null,
              colorScheme: colorScheme,
            ),
            if (showPlayer)
              for (final next in [true, false])
                SelectionActionButton(
                  id: next
                      ? SelectionActionId.playNext
                      : SelectionActionId.addToQueue,
                  icon: next ? Icons.playlist_play : Icons.queue_music,
                  label: next
                      ? context.l10n.trackPlayNext
                      : context.l10n.trackAddToQueue,
                  onPressed: canPlay
                      ? () => _withFiles(
                          tracks,
                          (files) => _playSelectedFiles(files, playNext: next),
                        )
                      : null,
                  colorScheme: colorScheme,
                ),
            if (isWishlist)
              SelectionActionButton(
                id: SelectionActionId.download,
                icon: Icons.download,
                label: '${context.l10n.settingsDownload} ($selectedCount)',
                onPressed: selectedCount > 0
                    ? () => _downloadSelected(tracks)
                    : null,
                colorScheme: colorScheme,
              ),
            SelectionActionButton(
              id: SelectionActionId.addToPlaylist,
              icon: Icons.playlist_add,
              label: '${context.l10n.collectionAddToPlaylist} ($selectedCount)',
              onPressed: selectedCount > 0
                  ? () => _addSelectedToPlaylist(tracks)
                  : null,
              colorScheme: colorScheme,
            ),
            if (widget.mode != LibraryTracksFolderMode.loved)
              loveSelectionButton(
                context,
                ref,
                tracks,
                onDone: exitSelectionMode,
              ),
            if (deviceTransferSupported && localCount > 0)
              SelectionActionButton(
                id: SelectionActionId.transferToDevice,
                icon: Icons.usb_rounded,
                label: context.l10n.deviceTransfer,
                onPressed: canPlay
                    ? () => _withFiles(
                        tracks,
                        (files) => _transferSelected(files, selectedCount),
                      )
                    : null,
                colorScheme: colorScheme,
              ),
            // Removing entries keeps the files, so it stays a plain action.
            // Desktop keeps file deletion a toolbar button beside it, as in
            // the Library selection bar.
            SelectionActionButton(
              id: SelectionActionId.removeFromList,
              onPressed: selectedCount > 0 ? _removeSelected : null,
              icon: Icons.remove_circle_outline,
              colorScheme: colorScheme,
              label: selectedCount > 0
                  ? '$_removeLabel ($selectedCount)'
                  : _removeLabel,
            ),
            if (isDesktopPlatform && localCount > 0)
              SelectionActionButton(
                id: SelectionActionId.delete,
                icon: Icons.delete_outline,
                label: deleteLabel,
                colorScheme: colorScheme,
                destructive: true,
                onPressed: _trackActionInProgress
                    ? null
                    : () => _withFiles(
                        tracks,
                        (files) => _deleteSelectedFiles(_localPaths(files)),
                      ),
              ),
          ],
        ),
        if (!isDesktopPlatform && localCount > 0) ...[
          const SizedBox(height: 8),
          DestructiveSelectionButton(
            count: _trackActionInProgress ? 0 : localCount,
            colorScheme: colorScheme,
            label: deleteLabel,
            onPressed: () => _withFiles(
              tracks,
              (files) => _deleteSelectedFiles(_localPaths(files)),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _pickCoverImage() async {
    final playlistId = widget.playlistId;
    if (playlistId == null) return;

    final picked = await FilePicker.pickFile(type: FileType.image);
    if (picked == null) return;

    Directory? materializedDir;
    try {
      var sourcePath = picked.path;
      if (sourcePath == null || sourcePath.isEmpty) {
        materializedDir = await Directory.systemTemp.createTemp(
          'mornye_playlist_cover_',
        );
        final pickedExtension = p.extension(picked.name);
        final materializedFile = File(
          p.join(
            materializedDir.path,
            'selected_cover${pickedExtension.isEmpty ? '.img' : pickedExtension}',
          ),
        );
        await materializedFile.writeAsBytes(
          await picked.readAsBytes(),
          flush: true,
        );
        sourcePath = materializedFile.path;
      }

      await ref
          .read(libraryCollectionsProvider.notifier)
          .setPlaylistCover(playlistId, sourcePath);
    } finally {
      try {
        if (materializedDir != null && await materializedDir.exists()) {
          await materializedDir.delete(recursive: true);
        }
      } catch (_) {
        // The cover has already been normalized into app storage.
      }
    }
  }

  Future<void> _removeCoverImage() async {
    final playlistId = widget.playlistId;
    if (playlistId == null) return;

    await ref
        .read(libraryCollectionsProvider.notifier)
        .removePlaylistCover(playlistId);
  }

  /// The Library's answer for the first cover. Another order asks again and
  /// keeps the last one until then.
  String? _firstCoverHere(String? stored) => ref
      .watch(localLibraryFirstCoverProvider(_folderData.coverRequest))
      .maybeWhen(
        data: (cover) => _firstCover = cover,
        orElse: () => _firstCover ?? stored,
      );

  Widget _buildAppBar(
    BuildContext context,
    ColorScheme colorScheme,
    String title,
    List<CollectionTrackEntry> entries,
    UserPlaylistCollection? playlist, {
    required int count,
  }) {
    final expandedHeight = calculateExpandedHeight(context);
    final customCoverPath = playlist?.coverImagePath;
    final isLovedMode = widget.mode == LibraryTracksFolderMode.loved;
    final isPlaylistMode = widget.mode == LibraryTracksFolderMode.playlist;
    // The cover the Library shows stands in until the songs name theirs.
    final rawCoverUrl = isLovedMode
        ? null
        : _folderData.firstCover ??
              (_loadedLate ? playlist?.previewCover : null);
    // A stored file path can name a file this device does not have, so the
    // Library answers every cover that is not a web address.
    final coverUrl =
        isLovedMode || entries.isEmpty || collectionCoverIsPortable(rawCoverUrl)
        ? rawCoverUrl
        : _firstCoverHere(rawCoverUrl);
    final hasCustomCover =
        customCoverPath != null && customCoverPath.isNotEmpty;
    final hasCoverUrl = coverUrl != null;
    final wide = collectionHeroLayout(context);
    final collage = wide && !hasCustomCover ? _collage() : null;
    Future<String?>? sample;
    Future<String?> findSongFile() => sample ??= firstTrackSongFile(
      [for (final entry in entries.take(16)) entry.track],
      library: LibraryDatabase.instance,
      history: HistoryDatabase.instance,
    );
    // Desktop: Mornye Link transfers of the whole collection while a phone
    // is connected.
    final linkTransfers =
        widget.mode != LibraryTracksFolderMode.wishlist &&
        entries.isNotEmpty &&
        watchDesktopLinkPhones(ref);
    final moreMenu =
        !isSelectionMode &&
            !_editingOrder &&
            (entries.isNotEmpty || isPlaylistMode)
        ? () => _moreMenuGroups(
            title,
            entries,
            playlist,
            linkTransfers: linkTransfers,
          )
        : null;

    final cacheWidth = detailHeaderCoverCacheWidth(context);
    final coverGlyph = isDesktopPlatform && context.isMornye
        ? mornyeIconFor(
            widget.mode == LibraryTracksFolderMode.playlist
                ? Icons.queue_music_rounded
                : _modeIcon(),
          )
        : _modeIcon();
    final coverFallback = Container(
      color: colorScheme.surfaceContainerHighest,
      child: Icon(coverGlyph, size: 80, color: colorScheme.onSurfaceVariant),
    );
    Widget squarePlaceholder([ColorScheme? tinted]) {
      final scheme = tinted ?? colorScheme;
      return Container(
        color: scheme.surfaceContainerHighest,
        child: Icon(coverGlyph, size: 48, color: scheme.onSurfaceVariant),
      );
    }

    Widget buildBackground() => hasCustomCover
        ? LocalOrNetworkCoverImage(
            url: customCoverPath,
            localCacheWidth: cacheWidth,
            fadeInDuration: Duration.zero,
            placeholder: (_) => coverFallback,
          )
        : hasCoverUrl || (isPlaylistMode && entries.isNotEmpty)
        ? LocalOrNetworkCoverImage(
            key: ValueKey(playlist?.id),
            url: coverUrl ?? '',
            findSongFile: findSongFile,
            fit: BoxFit.cover,
            localCacheWidth: cacheWidth,
            networkCacheWidth: cacheWidth,
            fadeInDuration: Duration.zero,
            urlTransform: (u) => highResCoverUrl(u) ?? u,
            placeholder: (_) => hasCoverUrl
                ? Container(color: colorScheme.surface)
                : coverFallback,
          )
        : coverFallback;
    // The embedded fallback can depend on the first songs and on which
    // files are available locally. A custom image survives the songs loading.
    final libraryVersion = ref.watch(
      localLibraryProvider.select((s) => s.loadedIndexVersion),
    );
    final source = hasCustomCover
        ? (customCoverPath, playlist?.updatedAt)
        : (playlist?.id, coverUrl, entries, libraryVersion);
    final background = _backdrop.resolve(context, (
      source,
      coverGlyph,
      cacheWidth,
      colorScheme,
    ), buildBackground);
    final sortable = !_editingOrder && !isSelectionMode && count > 1;
    // Never beside a manual reorder.
    final findable = !_editingOrder && count > 1;
    final toolbarActions = <Widget>[
      if (_editingOrder)
        // A Mornye computer saves from an accent capsule push button.
        DesktopPushButtonScope(
          child: ExpressiveButton(
            key: const ValueKey('collection-order-save'),
            text: !(context.isMornye && isDesktopPlatform),
            onPressed: !_orderChanged || _savingOrder || _draggingOrder
                ? null
                : _saveOrder,
            child: Text(context.l10n.dialogSave),
          ),
        ),
      if (sortable && isDesktopPlatform)
        CollectionTrackSortButton(sortKey: _sortKey),
      // Phones: Share stays a button; Sort and the rest share More. The
      // desktop header adds its own More from [moreMenu].
      if (moreMenu != null && !isDesktopPlatform)
        Builder(
          builder: (toolbar) => HeaderShareMore(
            // Known before its songs, which take a moment to read.
            onShare: count == 0
                ? null
                : () {
                    if (entries.isEmpty) return;
                    sharePlaylist(
                      toolbar,
                      name: title,
                      tracks: [for (final entry in entries) entry.track],
                    );
                  },
            onMore: (button) => showHeaderMenu(
              button,
              subject: MenuSubject(
                title: title,
                subtitle: context.l10n.tracksCount(entries.length),
                art: hasCustomCover ? customCoverPath : coverUrl,
                icon: switch (widget.mode) {
                  LibraryTracksFolderMode.loved => Icons.favorite,
                  LibraryTracksFolderMode.wishlist =>
                    Icons.bookmark_add_outlined,
                  LibraryTracksFolderMode.playlist => Icons.queue_music,
                },
              ),
              groups: [
                [
                  if (sortable)
                    collectionTrackSortAction(button, ref, _sortKey),
                  if (findable) collectionFindAction(button, _openFind),
                ],
                ...moreMenu(),
              ],
            ),
          ),
        ),
    ];

    // Mornye sets this header as the album pages': no title in the toolbar
    // at rest. A computer also has the small back button, and the action row
    // from the title's edge.
    final plain = isDesktopPlatform && context.isMornye;
    _centeredCover = context.isMornye && !isDesktopPlatform;

    Widget back({double? buttonSize, double iconSize = 22}) =>
        HeaderCircleButton(
          icon: isSelectionMode || _editingOrder
              ? Icons.close
              : Icons.arrow_back,
          tooltip: isSelectionMode || _editingOrder
              ? MaterialLocalizations.of(context).closeButtonTooltip
              : MaterialLocalizations.of(context).backButtonTooltip,
          buttonSize: buttonSize,
          iconSize: iconSize,
          onPressed: _editingOrder
              ? _cancelOrder
              : isSelectionMode
              ? exitSelectionMode
              : () => Navigator.pop(context),
        );
    Widget buildCover(BuildContext context, double coverSize) {
      if (hasCustomCover) {
        return CoverViewerTap(
          cover: customCoverPath,
          title: title,
          child: LocalOrNetworkCoverImage(
            url: customCoverPath,
            fit: BoxFit.cover,
            width: coverSize,
            height: coverSize,
            localCacheWidth: cacheWidth,
            placeholder: (_) => squarePlaceholder(),
          ),
        );
      }
      if (hasCoverUrl) {
        // The first song's cover stands in for the playlist's.
        return CoverViewerTap(
          cover: highResCoverUrl(coverUrl) ?? coverUrl,
          title: title,
          child: LocalOrNetworkCoverImage(
            url: coverUrl,
            findSongFile: findSongFile,
            fit: BoxFit.cover,
            width: coverSize,
            height: coverSize,
            localCacheWidth: cacheWidth,
            networkCacheWidth: cacheWidth,
            urlTransform: (u) => highResCoverUrl(u) ?? u,
            placeholder: (_) => squarePlaceholder(),
          ),
        );
      }
      if (isPlaylistMode && entries.isNotEmpty) {
        return LocalOrNetworkCoverImage(
          key: ValueKey(playlist?.id),
          url: '',
          width: coverSize,
          height: coverSize,
          localCacheWidth: cacheWidth,
          findSongFile: findSongFile,
          placeholder: (_) => squarePlaceholder(),
        );
      }
      return squarePlaceholder();
    }

    return AlbumDetailHeader(
      title: title,
      appBarTitle: _editingOrder
          ? context.l10n.playlistEditOrder
          : isSelectionMode
          ? context.l10n.selectionSelected(selectedIds.length)
          : context.isMornye
          ? null
          : title,
      expandedHeight: expandedHeight,
      showTitleInAppBar: false,
      showTitleListenable: showTitleNotifier,
      background: background,
      paletteSource: collage != null
          ? collage.tint
          : wide && hasCustomCover
          ? customCoverPath
          : coverUrl,
      blurAndScrimBackground: hasCustomCover || hasCoverUrl,
      hero: collage == null ? HeroPictureKind.cover : HeroPictureKind.collage,
      heroPicture: collage == null
          ? null
          : (_, side) => CollageArrival(
              before: _loadedLate
                  ? (context) => buildCover(context, side)
                  : null,
              child: TrackCollage(
                picks: collage.picks,
                lead: collage.lead,
                size: side,
                onPlay: (track) => _playFrom(
                  _folderData.tracks,
                  max(0, _folderData.tracks.indexOf(track)),
                ),
                // A song without a cover, among covers that tint the page.
                placeholder: (context) =>
                    squarePlaceholder(Theme.of(context).colorScheme),
              ),
            ),
      // Another cover, or none once the last song is gone, fades in.
      coverBuilder: (context, size) => AnimatedSwitcher(
        duration: AppMotion.effects(context, _coverFade).duration,
        layoutBuilder: (current, previous) =>
            Stack(fit: StackFit.expand, children: [...previous, ?current]),
        child: KeyedSubtree(
          key: ValueKey(
            hasCustomCover ? customCoverPath : coverUrl ?? entries.isEmpty,
          ),
          child: buildCover(context, size),
        ),
      ),
      meta: count > 0
          ? LinkKeptMetaRow(
              collection: _keptCollection(playlist),
              items: [
                HeaderMetaItem(
                  context.l10n.tracksCount(count),
                  icon: plain ? null : _modeIcon(),
                ),
              ],
            )
          : null,
      // Play is the one wide action, between Download All and Shuffle.
      actions: count == 0 || _editingOrder
          ? null
          : plain
          // Shuffle, Play, then Download All, as the album pages order them.
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                _buildShuffleButton(),
                _buildPlayAllCenterButton(_folderData.tracks),
                _buildDownloadAllCenterButton(_folderData.tracks, count),
              ],
            )
          : context.isMornye
          // Download All stands where an album has "+".
          ? MornyePlayRow(
              playLabel: context.l10n.tooltipPlay,
              onPlay: () => _playAll(_folderData.tracks),
              leading: [
                MornyePlayRowButton(
                  key: const ValueKey('collection-shuffle'),
                  icon: Icons.shuffle,
                  tooltip: context.l10n.actionShuffle,
                  onPressed: () => _shuffleAll(_folderData.tracks),
                ),
              ],
              trailing: [
                MornyePlayRowButton(
                  key: const ValueKey('collection-download-all'),
                  icon: Icons.download_rounded,
                  tooltip: context.l10n.downloadAllCount(count),
                  onPressed: () => _confirmDownloadAll(_folderData.tracks),
                ),
              ],
            )
          : Builder(
              builder: (context) => switch (HeroScope.placeOf(context)) {
                HeroPlace.corner => _buildHeroPlay(_folderData.tracks),
                HeroPlace.row => HeroActionRow(
                  children: [
                    HeroRowButton(
                      key: const ValueKey('collection-download-all'),
                      icon: Icons.download_rounded,
                      label: context.l10n.downloadAllCount(count),
                      onPressed: () => _confirmDownloadAll(_folderData.tracks),
                    ),
                    HeroRowButton(
                      key: const ValueKey('collection-shuffle'),
                      icon: Icons.shuffle,
                      label: context.l10n.actionShuffle,
                      onPressed: () => _shuffleAll(_folderData.tracks),
                    ),
                  ],
                ),
                // A computer's Play is as wide as its label.
                _ when isDesktopPlatform => Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    _buildDownloadAllCenterButton(_folderData.tracks, count),
                    Flexible(
                      child: _buildPlayAllCenterButton(_folderData.tracks),
                    ),
                    _buildShuffleButton(),
                  ],
                ),
                _ => ExpressiveButtonGroup(
                  flexible: const {1},
                  spacing: 8,
                  children: [
                    _buildDownloadAllCenterButton(_folderData.tracks, count),
                    _buildPlayAllCenterButton(_folderData.tracks),
                    _buildShuffleButton(),
                  ],
                ),
              },
            ),
      appBarActions: [
        if (toolbarActions.isNotEmpty)
          HeaderToolbarGroup(children: toolbarActions),
      ],
      toolbarSearch: findable && isDesktopPlatform
          ? CollectionFindField(find: _find, title: title)
          : null,
      columnNames: isDesktopPlatform && count > 0 && !_editingOrder,
      moreMenu: moreMenu,
      // Centered so the tight leading slot cannot stretch it; the computer
      // header of Mornye places its 36 pt button itself.
      leading: plain
          ? back(buttonSize: 36, iconSize: 18)
          // The header leaves out the way back beside a tablet's sidebar.
          : context.isMornye &&
                !isSelectionMode &&
                !_editingOrder &&
                SidebarRootPage.of(context)
          ? null
          : Center(widthFactor: 1, child: back()),
    );
  }

  /// The covers of the wide header and the song that leads them, or null
  /// while the list spans too few albums for a collage.
  ({List<Track> picks, Track? lead, String? tint})? _collage() {
    final tracks = _folderData.tracks;
    if (!identical(tracks, _collagedFrom)) {
      _collagedFrom = tracks;
      _collageLead = null;
      _collagePicks = collagePicks(
        tracks,
        album: collageTrackKey,
        hasCover: (track) => track.coverUrl?.trim().isNotEmpty ?? false,
      );
    }
    final picks = _collagePicks;
    if (picks.length < CoverCollage.fewest) return null;
    final playing = ref.watch(currentTrackIndexProvider(tracks));
    // The last song to play here keeps its place once the music moves on.
    if (playing >= 0) _collageLead = tracks[playing];
    final cover = watchTrackCover(ref, _collageLead ?? picks.first);
    if (cover != null) _collageTint = cover;
    return (picks: picks, lead: _collageLead, tint: _collageTint);
  }

  /// Play in the corner of the wide cover, or Pause while a song of this
  /// list plays.
  Widget _buildHeroPlay(List<Track> tracks) => Consumer(
    builder: (context, ref, _) {
      final current = ref.watch(currentTrackIndexProvider(tracks)) >= 0;
      final playing = current && ref.watch(playbackPlayingProvider);
      return HeroMainButton(
        icon: playing ? Icons.pause : Icons.play_arrow,
        label: playing ? context.l10n.actionPause : context.l10n.tooltipPlay,
        playing: playing,
        onPressed: current
            ? () => ref
                  .read(musicPlayerControllerProvider)
                  .togglePlayPause(playing)
            : () => _playAll(tracks),
      );
    },
  );

  Widget _buildShuffleButton() => HeaderCircleButton(
    key: const ValueKey('collection-shuffle'),
    icon: Icons.shuffle,
    tooltip: context.l10n.actionShuffle,
    tonal: true,
    onPressed: () => _shuffleAll(_folderData.tracks),
  );

  Widget _buildPlayAllCenterButton(List<Track> tracks) {
    return HeaderFilledButton(
      icon: Icons.play_arrow_rounded,
      label: context.l10n.tooltipPlay,
      onPressed: () => _playAll(tracks),
    );
  }

  Widget _buildDownloadAllCenterButton(List<Track> tracks, int count) {
    return HeaderCircleButton(
      key: const ValueKey('collection-download-all'),
      icon: Icons.download_rounded,
      tooltip: context.l10n.downloadAllCount(count),
      tonal: true,
      onPressed: () => _confirmDownloadAll(tracks),
    );
  }

  Future<void> _playAll(List<Track> tracks) async {
    if (tracks.isEmpty) return;

    try {
      await ref.read(musicPlayerControllerProvider).setShuffle(false);
      await _playList(ref, widget.playlistId, tracks, 0);
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  /// Starts from a random song, then turns shuffle on, so a list with
  /// nothing to play leaves shuffle as it was.
  Future<void> _shuffleAll(List<Track> tracks) async {
    if (tracks.isEmpty) return;

    try {
      await _playList(
        ref,
        widget.playlistId,
        tracks,
        Random().nextInt(tracks.length),
      );
      await ref.read(musicPlayerControllerProvider).setShuffle(true);
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  void _confirmDownloadAll(List<Track> tracks) {
    if (tracks.isEmpty) return;
    confirmDownloadAll(context, ref, tracks.length, () => _downloadAll(tracks));
  }

  Future<void> _downloadAll(
    List<Track> tracks, {
    VoidCallback? onQueued,
  }) async {
    final playlistName = widget.mode == LibraryTracksFolderMode.playlist
        ? playlist?.name ?? context.l10n.collectionPlaylist
        : null;
    await queueTracksSkippingDownloaded(
      context,
      ref,
      tracks,
      artistNameForPicker: switch (widget.mode) {
        LibraryTracksFolderMode.wishlist => context.l10n.collectionWishlist,
        LibraryTracksFolderMode.loved => context.l10n.collectionLoved,
        LibraryTracksFolderMode.playlist => context.l10n.collectionPlaylist,
      },
      playlistName: playlistName,
      onQueued: onQueued,
    );
  }

  /// The Mornye Link kept collection id of this page: Loved or the playlist.
  String? _keptCollection(UserPlaylistCollection? playlist) {
    switch (widget.mode) {
      case LibraryTracksFolderMode.loved:
        return linkKeptLoved;
      case LibraryTracksFolderMode.playlist:
        final id = widget.playlistId ?? playlist?.id;
        return id == null || id.isEmpty ? null : linkKeptPlaylist(id);
      case LibraryTracksFolderMode.wishlist:
        return null;
    }
  }

  /// The actions behind the header's More button, built when it opens.
  List<List<ContextMenuAction>> _moreMenuGroups(
    String title,
    List<CollectionTrackEntry> entries,
    UserPlaylistCollection? playlist, {
    required bool linkTransfers,
  }) {
    final isPlaylistMode = widget.mode == LibraryTracksFolderMode.playlist;
    final hasCustomCover = playlist?.coverImagePath?.isNotEmpty ?? false;
    final tracks = [for (final entry in entries) entry.track];
    final owned = widget.mode == LibraryTracksFolderMode.wishlist
        ? ref.read(wishlistOwnedKeysProvider).value ?? const <String>{}
        : const <String>{};
    return [
      if (entries.isNotEmpty)
        trackListQueueActions(context, ref, () async => tracks),
      [
        if (entries.isNotEmpty) ...[
          networkOfflineTracksAction(context, ref, tracks),
          ?collectionDeviceTransferAction(
            context,
            ref,
            [for (final entry in _savedEntries) entry.track],
            (
              title: title,
              id: '${widget.mode.name}:${widget.playlistId ?? playlist?.id ?? ''}',
            ),
          ),
          ContextMenuAction(
            icon: Icons.ios_share,
            label: context.l10n.collectionExportM3u,
            kind: MenuKind.send,
            onSelected: () => _exportAsM3u8(context, title, _savedEntries),
          ),
        ],
        if (isPlaylistMode) ?linkTrackTransferAction(context, ref, tracks),
        if (_keptCollection(playlist) case final collection?)
          ?linkKeepAction(context, ref, collection),
      ],
      if (linkTransfers) desktopLinkTransferTrackActions(context, ref, tracks),
      [
        // Never while Find narrows the list.
        if (entries.length > 1 && !_find.active)
          ContextMenuAction(
            icon: Icons.swap_vert,
            label: context.l10n.playlistEditOrder,
            kind: MenuKind.reorder,
            onSelected: () => _editOrder(_savedEntries),
          ),
        if (isPlaylistMode) ...[
          ContextMenuAction(
            icon: Icons.edit_outlined,
            label: context.l10n.collectionRenamePlaylist,
            kind: MenuKind.rename,
            hosted: true,
            onSelected: () async {
              final id = widget.playlistId ?? playlist?.id;
              if (id == null || id.isEmpty) return;
              await _renamePlaylist(context, id, playlist?.name ?? title);
            },
          ),
          ContextMenuAction(
            icon: Icons.image_outlined,
            label: context.l10n.collectionPlaylistChangeCover,
            onSelected: _pickCoverImage,
          ),
        ],
        if (_homePin(title, playlist) case final pin?)
          homePinMenuAction(context, ref, pin),
      ],
      if (owned.isNotEmpty)
        [
          ContextMenuAction(
            icon: Icons.playlist_remove,
            label: context.l10n.wishlistRemoveOwned(owned.length),
            kind: MenuKind.asks,
            destructive: true,
            onSelected: () => _removeOwned(owned),
          ),
        ],
      if (isPlaylistMode && hasCustomCover)
        [
          ContextMenuAction(
            icon: Icons.delete_outline,
            label: context.l10n.collectionPlaylistRemoveCover,
            destructive: true,
            onSelected: _removeCoverImage,
          ),
        ],
    ];
  }

  /// The Home pin of this playlist or of Loved; the Wishlist has none.
  HomePin? _homePin(String title, UserPlaylistCollection? playlist) {
    switch (widget.mode) {
      case LibraryTracksFolderMode.loved:
        return HomePin.loved;
      case LibraryTracksFolderMode.playlist:
        final id = widget.playlistId ?? playlist?.id;
        if (id == null || id.isEmpty) return null;
        return HomePin.playlist(id: id, name: playlist?.name ?? title);
      case LibraryTracksFolderMode.wishlist:
        return null;
    }
  }

  Future<void> _renamePlaylist(
    BuildContext context,
    String playlistId,
    String currentName,
  ) async {
    final nextName = await promptPlaylistName(
      context,
      title: context.l10n.collectionRenamePlaylist,
      confirmLabel: context.l10n.dialogSave,
      initialName: currentName,
    );

    if (nextName == null || nextName.trim().isEmpty || !context.mounted) {
      return;
    }

    await ref
        .read(libraryCollectionsProvider.notifier)
        .renamePlaylist(playlistId, nextName.trim());

    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.collectionPlaylistRenamed),
    );
  }
}

/// Plays [tracks] from [index]; [playlistId] names the playlist they are
/// from, if any, for the sidebar to mark.
Future<void> _playList(
  WidgetRef ref,
  String? playlistId,
  List<Track> tracks,
  int index,
) => ref
    .read(playingPlaylistProvider.notifier)
    .follow(
      playlistId,
      () => ref
          .read(playbackProvider.notifier)
          .playTrackList(tracks, startIndex: index),
    );

class _CollectionTrackTile extends ConsumerWidget {
  final CollectionTrackEntry entry;
  final String? artworkSource;
  final LibraryTracksFolderMode mode;
  final String? playlistId;
  final List<Track> folderTracks;
  final int trackIndex;
  final ProviderListenable<bool> history;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Opens the song's menu from its More glyph, which then stands in for the
  /// row's button. See [AlbumTrackTile.onMore].
  final void Function(BuildContext button, bool isPlaying, VoidCallback play)?
  onMore;

  const _CollectionTrackTile({
    required this.entry,
    this.artworkSource,
    required this.mode,
    required this.playlistId,
    required this.folderTracks,
    required this.trackIndex,
    required this.history,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.onTap,
    this.onLongPress,
    this.onMore,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = entry.track;
    final rawCoverUrl = _resolveRawCoverUrl(track);
    final effectiveCoverUrl = collectionCoverIsPortable(rawCoverUrl)
        ? rawCoverUrl
        : ref
              .watch(
                localLibraryCoverProvider(LocalLibraryCoverRequest.of(track)),
              )
              .maybeWhen(data: (cover) => cover, orElse: () => rawCoverUrl);

    final isInHistory = ref.watch(history);
    final inMemoryHistoryItem = ref.watch(
      downloadHistoryProvider.select((state) {
        final byId = state.getBySpotifyId(track.id);
        if (byId != null) return byId;
        final isrc = track.isrc?.trim();
        if (isrc != null && isrc.isNotEmpty) {
          final byIsrc = state.getByIsrc(isrc);
          if (byIsrc != null) return byIsrc;
        }
        return state.findByTrackAndArtist(track.name, track.artistName);
      }),
    );
    final showLocalLibraryIndicator = ref.watch(
      settingsProvider.select(
        (s) => s.localLibraryEnabled && s.localLibraryShowDuplicates,
      ),
    );
    final isInLocalLibrary = showLocalLibraryIndicator
        ? ref.watch(
            localLibraryProvider.select((state) {
              final isrc = track.isrc?.trim();
              return state.existsInLibrary(
                isrc: isrc,
                trackName: track.name,
                artistName: track.artistName,
              );
            }),
          )
        : false;

    final heroTag = inMemoryHistoryItem != null
        ? 'cover_${inMemoryHistoryItem.id}'
        : null;
    final playback = ref.watch(
      catalogTrackPlaybackUiProvider(catalogTrackKey(track)),
    );
    final isCurrent = playback.isCurrent;
    final isPlaying = playback.isPlaying;
    final hasFile = isInHistory || isInLocalLibrary;
    // Songs with a file queue as the selection bar queues them.
    final queueSwipe = hasFile
        ? mediaQueueSwipe(
            ref,
            () => resolveCollectionTrackFiles(
              ref.read(playbackProvider.notifier),
              [track],
            ),
          )
        : null;
    final VoidCallback play = isCurrent
        ? () =>
              ref.read(musicPlayerControllerProvider).togglePlayPause(isPlaying)
        : () => _playFromHere(context, ref);
    void openDetails() => _navigateToMetadata(context, ref);

    return TrackCard(
      style: collectionTrackCardStyle(context),
      queueSwipe: queueSwipe,
      isSelectionMode: isSelectionMode,
      isSelected: isSelected,
      isCurrent: isCurrent,
      isPlaying: isPlaying,
      leadingArtwork: true,
      leadingWidth: context.tokens.coverCompact,
      leading: HeroMode(
        enabled: heroTag != null,
        child: Builder(
          builder: (context) {
            final size = context.tokens.coverCompact;
            final cover = ClipRRect(
              borderRadius: context.tokens.borderRadiusThumb,
              child: TrackArtworkThumbnail(
                source:
                    artworkSource ??
                    inMemoryHistoryItem?.originFilePath ??
                    inMemoryHistoryItem?.filePath ??
                    '',
                title: track.name,
                artist: track.artistName,
                album: track.albumName,
                size: size,
                child: _buildTrackCover(
                  context,
                  effectiveCoverUrl ?? inMemoryHistoryItem?.coverUrl ?? '',
                  size,
                  songFile: inMemoryHistoryItem?.filePath ?? artworkSource,
                  hasFile: hasFile,
                ),
              ),
            );
            return heroTag != null
                ? Hero(
                    tag: heroTag,
                    transitionOnUserGestures: heroFollowsBackSwipe(context),
                    child: cover,
                  )
                : cover;
          },
        ),
      ),
      title: track.name,
      subtitle: Row(
        children: [
          Flexible(
            child: Text(
              track.artistName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (isInLocalLibrary || isInHistory) ...[
            const SizedBox(width: 6),
            const InLibraryBadge(),
          ],
        ],
      ),
      columns: SongColumns.of(
        context,
        album: track.albumName,
        time: track.duration > 0 ? formatClock(track.duration) : null,
      ),
      // The button reads its colours inside the row, which follow the fill
      // of the current track.
      trailing: hasFile && onMore != null
          ? AlbumRowMoreButton(
              onPressed: (button) => onMore!(button, isPlaying, play),
            )
          : hasFile
          ? Builder(
              builder: (context) {
                final colorScheme = Theme.of(context).colorScheme;
                // A Material phone or tablet row ends in the album rows'
                // play button.
                final playButton = !context.isMornye && !isDesktopPlatform
                    ? AlbumTrackPlayButton(isPlaying: isPlaying, onPlay: play)
                    : AppIconButton(
                        tooltip: isPlaying
                            ? context.l10n.actionPause
                            : context.l10n.tooltipPlay,
                        onPressed: play,
                        icon: Icon(
                          isPlaying ? Icons.pause : Icons.play_arrow,
                          color: colorScheme.primary,
                        ),
                        style: IconButton.styleFrom(
                          minimumSize: Size.square(
                            context.tokens.minTouchTarget,
                          ),
                          backgroundColor: colorScheme.primaryContainer
                              .withValues(alpha: 0.3),
                        ),
                      );
                // A wishlist tap downloads, so its button stays Play.
                return mode == LibraryTracksFolderMode.wishlist
                    ? playButton
                    : SongRowButton(
                        playButton: playButton,
                        onOpenDetails: openDetails,
                      );
              },
            )
          // A song with no file yet can still be sampled.
          : track.hasPreview
          ? PreviewButton(track: track)
          : null,
      onTap: isSelectionMode
          ? onTap
          : mode == LibraryTracksFolderMode.wishlist
          ? () => _downloadTrack(context, ref)
          : hasFile
          ? songRowTap(ref, openDetails: openDetails, play: play)
          : openDetails,
      onLongPress: onLongPress,
    );
  }

  Future<void> _playFromHere(BuildContext context, WidgetRef ref) async {
    try {
      await _playList(ref, playlistId, folderTracks, trackIndex);
    } catch (error) {
      if (!context.mounted) return;
      showCannotOpenFileSnackBar(context, error);
    }
  }

  Widget _buildTrackCover(
    BuildContext context,
    String coverUrl,
    double size, {
    String? songFile,
    required bool hasFile,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget placeholder() => Container(
      width: size,
      height: size,
      color: colorScheme.surfaceContainerHighest,
      child: Icon(
        context.adaptiveIcon(Icons.music_note),
        color: colorScheme.onSurfaceVariant,
      ),
    );

    return LocalOrNetworkCoverImage(
      key: ValueKey(entry.key),
      url: coverUrl,
      width: size,
      height: size,
      networkCacheWidth: (size * 2).toInt(),
      fadeInDuration: const Duration(milliseconds: 180),
      fadeOutDuration: const Duration(milliseconds: 90),
      placeholder: (_) => placeholder(),
      songFile: songFile,
      // A file outside the recent History in memory is read only once the
      // cover fails.
      findSongFile: songFile == null && hasFile
          ? () => firstTrackSongFile(
              [entry.track],
              library: LibraryDatabase.instance,
              history: HistoryDatabase.instance,
            )
          : null,
    );
  }

  void _downloadTrack(BuildContext context, WidgetRef ref) {
    downloadSingleTrack(context, ref, entry.track);
  }

  Future<void> _navigateToMetadata(BuildContext context, WidgetRef ref) =>
      _openCollectionTrack(context, ref, entry.track);
}

/// Opens the metadata of [track]'s downloaded or library file, or downloads
/// it when there is none.
Future<void> _openCollectionTrack(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final historyNotifier = ref.read(downloadHistoryProvider.notifier);

  var historyItem = await historyNotifier.getBySpotifyIdAsync(track.id);
  if (!context.mounted) return;

  if (historyItem == null && track.isrc != null && track.isrc!.isNotEmpty) {
    historyItem = await historyNotifier.getByIsrcAsync(track.isrc!);
    if (!context.mounted) return;
  }

  historyItem ??= await historyNotifier.findByTrackAndArtistAsync(
    track.name,
    track.artistName,
  );
  if (!context.mounted) return;

  if (historyItem != null) {
    await openDownloadedTrackDetails(context, historyItem);
    return;
  }

  final localItem = ref.read(settingsProvider).localLibraryEnabled
      ? await ref
            .read(localLibraryProvider.notifier)
            .findExistingAsync(
              isrc: track.isrc,
              trackName: track.name,
              artistName: track.artistName,
            )
      : null;
  if (!context.mounted) return;

  if (localItem != null) {
    await prepareTrackDetailsCover(
      context,
      localItem.filePath,
      fallback: localItem.coverPath,
    );
    if (!context.mounted) return;
    await Navigator.of(context).push(
      slidePageRoute<void>(page: TrackMetadataScreen(localItem: localItem)),
    );
    return;
  }

  downloadSingleTrack(context, ref, track);
}
