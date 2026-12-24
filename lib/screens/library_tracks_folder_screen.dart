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
import 'package:mornye/widgets/desktop/track_list_table.dart';
import 'package:mornye/widgets/desktop/track_table.dart' show TrackTableLayout;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/home_pin_action.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/services/file_export.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/album_track_tile.dart' show AlbumTrackPlayButton;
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
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/track_file_resolver.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/providers/download_queue_provider.dart';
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
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/controllers/confirm_and_delete_tracks.dart';
import 'package:mornye/controllers/library_tracks_folder_data.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/widgets/collection_find.dart';
import 'package:mornye/widgets/collection_queue_actions.dart';
import 'package:mornye/widgets/collection_reorder_sliver.dart';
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
  final _folderData = LibraryTracksFolderData();
  final _backdrop = CollectionBackdrop();

  /// Whether the header shows the centered cover of a Mornye phone.
  bool _centeredCover = false;

  @override
  double get titleRevealOffset => _centeredCover
      ? mornyeCenteredTitleOffset(context)
      : super.titleRevealOffset;

  /// Songs just removed, kept on screen while their rows close up.
  final _leavingRows = LeavingRows<String>();

  /// Find narrows the rows; the header, Play and lookups keep every song.
  final _find = CollectionFind();
  final _findMatcher = CollectionFindMatcher<CollectionTrackEntry>(
    (entry) => collectionFindSongText(
      entry.track.name,
      entry.track.artistName,
      entry.track.albumName,
    ),
  );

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

  Future<void> _removeSelected(List<CollectionTrackEntry> entries) async {
    final keysToRemove = selectedIds.toSet();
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

    exitSelectionMode();

    if (!mounted) return;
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

  void _downloadSelected(List<CollectionTrackEntry> entries) {
    _downloadAll(
      entries
          .where((entry) => selectedIds.contains(entry.key))
          .map((entry) => entry.track)
          .toList(growable: false),
      onQueued: exitSelectionMode,
    );
  }

  void _addSelectedToPlaylist(List<CollectionTrackEntry> entries) {
    final selectedTracks = entries
        .where((e) => selectedIds.contains(e.key))
        .map((e) => e.track)
        .toList(growable: false);
    if (selectedTracks.isEmpty) return;

    showAddTracksToPlaylistSheet(context, ref, selectedTracks);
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

    _savedEntries = entries;
    final sort = ref.watch(
      collectionTrackSortsProvider.select(
        (sorts) => sorts[_sortKey] ?? CollectionTrackSort.custom,
      ),
    );
    entries = _orderDraft ?? _sortedEntries(entries, sort);
    _folderData.update(entries);
    // Where each shown song stands in the whole list, while Find narrows it.
    final findRows = _editingOrder
        ? null
        : _findMatcher.rows(entries, _find.query);
    final shownEntries = collectionFindShown(entries, findRows);
    final ids = collectionFindShown(_folderData.ids, findRows);
    pruneSelection(findRows == null ? _folderData.keys : ids.toSet());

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
    final isLovedMode = widget.mode == LibraryTracksFolderMode.loved;
    final isLovedGrid =
        isLovedMode &&
        ref.watch(settingsProvider.select((s) => s.historyViewMode)) == 'grid';
    final folderTracks = _folderData.tracks;
    // The desktop table and its keyboard actions share all the flags.
    // Phone rows subscribe individually in the displayed order.
    final inHistory = isDesktopPlatform && !_editingOrder
        ? _folderData.inHistory(
            ref.watch(
              downloadHistoryVisibleBatchExistsProvider(
                _folderData.historyRequest,
              ),
            ),
          )
        : null;
    final rowHistory = !isDesktopPlatform && !_editingOrder
        ? _folderData.historyForRows
        : null;
    // New words lay out their rows at once; a song removed while they stay
    // still closes up.
    final rowSlots = _leavingRows.slots(
      ids,
      membership: findRows == null ? _folderData.keys : null,
      animate:
          rowHistory != null &&
          materialRefreshedLayout(context) &&
          !MediaQuery.disableAnimationsOf(context),
      identity: (
        widget.mode,
        widget.playlistId,
        sort,
        findRows == null ? null : _find.query.terms.join(' '),
      ),
    );
    // Only while a row closes up do slots and songs differ.
    final rowIndex = identical(rowSlots, ids)
        ? null
        : {
            for (var i = 0; i < shownEntries.length; i++)
              shownEntries[i].key: i,
          };
    // A found song's place in the whole list, which it plays from.
    int whole(int index) => findRows?[index] ?? index;
    final needsSongFiles =
        TrackArtworkFolder.instance.enabled ||
        (isDesktopPlatform && _folderData.needsDesktopCoverLookup);
    final artworkSources = needsSongFiles && folderTracks.isNotEmpty
        ? ref.watch(collectionArtworkSourcesProvider(folderTracks)).value
        : null;
    slideSelectIds = ids;
    // The desktop table builds every row at once, so one lookup answers the
    // covers the rows cannot load from their own stored path.
    List<String?>? resolvedCovers;
    if (isDesktopPlatform &&
        !_editingOrder &&
        _folderData.needsDesktopCoverLookup) {
      resolvedCovers = ref
          .watch(localLibraryCoversProvider(_folderData.coverRequest))
          .maybeWhen(data: (covers) => covers, orElse: () => null);
    }
    final scaffold = CollectionScaffold(
      scrollController: scrollController,
      isSelectionMode: showsSelectionBar,
      onExitSelectionMode: exitSelectionMode,
      selectionBarBuilder: showsSelectionBar
          ? _selectionBarBuilder(context, colorScheme, entries, ids)
          : null,
      appBar: _find.isOpen && !isDesktopPlatform
          ? CollectionFindBar(find: _find, title: title, onClose: _closeFind)
          : _buildAppBar(context, colorScheme, title, entries, playlist),
      slivers: [
        if (_editingOrder && isDesktopPlatform && context.isMornye)
          // A quiet note over the song covers, as the table's footer.
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                TrackTableLayout.titleStartFor(context) +
                    wideListInset(context),
                4,
                TrackTableLayout.libraryGutter + wideListInset(context),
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
                connectedRunTitleInset + wideListInset(context),
                16,
                connectedRunTitleInset + wideListInset(context),
                12,
              ),
              child: Text(context.l10n.playlistEditOrderDescription),
            ),
          ),
        if (loadingPlaylist)
          SliverToBoxAdapter(
            child: TrackListSkeleton(
              itemCount: min(playlist?.trackCount ?? 8, 8),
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
        else if (shownEntries.isEmpty)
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
        else if (isLovedGrid)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              max(16.0, wideListInset(context)),
              collectionRunTopGap(context),
              max(16.0, wideListInset(context)),
              24,
            ),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 180,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.66,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final entry = shownEntries[index];
                final trackIndex = whole(index);
                final isSelected = selectedIds.contains(entry.key);
                return _CollectionTrackGridCard(
                  key: ValueKey(entry.key),
                  entry: entry,
                  artworkSource: artworkSources?[trackIndex],
                  playlistId: widget.playlistId,
                  folderTracks: folderTracks,
                  trackIndex: trackIndex,
                  isSelectionMode: isSelectionMode,
                  isSelected: isSelected,
                  onTap: isSelectionMode
                      ? () => toggleSelection(entry.key)
                      : null,
                  onLongPress: () => holdToSelect(entry.key),
                  onContextMenu: inHistory == null
                      ? null
                      : (position) => showSelectionMenu(
                          entry.key,
                          () => _showEntryMenu(
                            context,
                            entries,
                            folderTracks,
                            inHistory,
                            trackIndex,
                            position,
                          ),
                        ),
                );
              }, childCount: shownEntries.length),
            ),
          )
        else if (inHistory != null)
          TrackListTable(
            tracks: collectionFindShown(folderTracks, findRows),
            ids: ids,
            isInHistory: collectionFindShown(inHistory, findRows),
            selectedIds: selectedIds,
            onSelect: applyDesktopClick,
            onActivate: (index) =>
                _activateEntry(entries, folderTracks, inHistory, whole(index)),
            onContextMenu: (index, position) => showSelectionMenu(
              entries[whole(index)].key,
              () => _showEntryMenu(
                context,
                entries,
                folderTracks,
                inHistory,
                whole(index),
                position,
              ),
            ),
            showArtwork: true,
            showAlbum: true,
            // Found songs keep their numbers and the whole list's columns.
            numbers: findRows == null
                ? null
                : [for (final row in findRows) row + 1],
            showQuality: findRows == null
                ? null
                : folderTracks.any(
                    (track) => track.audioQuality?.isNotEmpty ?? false,
                  ),
            covers: _folderData.needsDesktopCoverLookup
                ? switch (_folderData.desktopCovers(resolvedCovers)) {
                    final covers? => collectionFindShown(covers, findRows),
                    null => null,
                  }
                : null,
            artworkSources: artworkSources == null
                ? null
                : collectionFindShown(artworkSources, findRows),
          )
        else if (rowHistory != null)
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: wideListInset(context),
            ).copyWith(top: _find.isOpen ? 0 : collectionRunTopGap(context)),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, slot) {
                  final key = rowSlots[slot];
                  // A song just removed closes up where it stood.
                  final index = rowIndex == null ? slot : rowIndex[key];
                  if (index == null) {
                    return LeavingRow.gone(
                      _leavingRows,
                      key,
                      onGone: () => setState(() => _leavingRows.gone(key)),
                    );
                  }
                  final entry = shownEntries[index];
                  final trackIndex = whole(index);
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
                          animate: !_find.active,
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
        if (playlist case final playlist?
            when playlist.tracks.isNotEmpty &&
                !showsSelectionBar &&
                !_editingOrder &&
                !_find.active)
          CollectionEndSliver(
            key: ValueKey(playlist.id),
            builder: (context) => [
              CollectionSuggestionsSliver(
                collectionKey: 'playlist:${playlist.id}',
                // The newest additions say most about where the playlist goes.
                tracks: _folderData.newestFirstTracks,
                playlistId: playlist.id,
              ),
            ],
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
        onSelectAll: shownEntries.isEmpty || _editingOrder
            ? null
            : () => selectAll(ids),
        onClearSelection: _editingOrder
            ? _cancelOrder
            : isSelectionMode
            ? exitSelectionMode
            : null,
        onDelete: isSelectionMode ? () => _removeSelected(entries) : null,
        onActivate: () {
          if (inHistory == null) return;
          final index = entries.indexWhere(
            (entry) => entry.key == selectionAnchorId,
          );
          if (index >= 0) {
            _activateEntry(entries, folderTracks, inHistory, index);
          }
        },
        child: scaffold,
      ),
    );
  }

  /// Double click and Enter on a desktop row: plays a track that has a file
  /// (a download or a Local Library song), downloads a wishlist one, and
  /// otherwise opens what the mobile row opens.
  Future<void> _activateEntry(
    List<CollectionTrackEntry> entries,
    List<Track> tracks,
    List<bool> inHistory,
    int index,
  ) async {
    final track = entries[index].track;
    if (inHistory[index]) {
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

  CollectionTrackFilesRequest _selectedTrackFiles(
    List<CollectionTrackEntry> entries,
  ) => CollectionTrackFilesRequest([
    for (final entry in entries)
      if (selectedIds.contains(entry.key)) entry.track,
  ]);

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

  Future<void> _deleteSelectedFiles(List<PlayableMedia> media) async {
    final paths = {
      for (final item in media)
        if (!item.isNetwork && !isCueVirtualPath(item.source)) item.source,
    }.toList();
    if (paths.isEmpty || _trackActionInProgress) return;
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _trackActionInProgress = true);
    try {
      await confirmAndDeleteTracks(
        context: context,
        ids: paths,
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

  /// The right-click menu of a desktop row: the selection bar's actions for
  /// the selection the row joins, after the row's own Play and details, which
  /// end the selection.
  Future<bool> _showEntryMenu(
    BuildContext context,
    List<CollectionTrackEntry> entries,
    List<Track> tracks,
    List<bool> inHistory,
    int index,
    Offset position,
  ) async {
    final l10n = context.l10n;
    final count = selectedIds.length;
    final request = _selectedTrackFiles(entries);
    final flacCandidates = ref
        .read(collectionTrackFlacCandidatesProvider(request).future)
        .catchError((Object _) => <LocalLibraryItem>[]);
    final media = await ref
        .read(collectionTrackFilesProvider(request).future)
        .catchError((Object _) => <PlayableMedia>[]);
    final flacEligible = await flacCandidates;
    final canPlay = inHistory[index] || await _hasFile(tracks[index]);
    if (!mounted ||
        !context.mounted ||
        request != _selectedTrackFiles(entries)) {
      return false;
    }
    final showPlayer = ref.read(playerUiEnabledProvider);
    final localCount = media
        .where((item) => !item.isNetwork && !isCueVirtualPath(item.source))
        .map((item) => item.source)
        .toSet()
        .length;
    return showContextMenu(
      context,
      position: position,
      groups: [
        [
          if (canPlay)
            ContextMenuAction(
              icon: Icons.play_arrow,
              label: l10n.tooltipPlay,
              onSelected: () {
                exitSelectionMode();
                _playFrom(tracks, index);
              },
            ),
          if (count == 1)
            ContextMenuAction(
              icon: Icons.info_outline,
              label: l10n.desktopMenuShowDetails,
              onSelected: () {
                exitSelectionMode();
                _openCollectionTrack(this.context, ref, tracks[index]);
              },
            ),
        ],
        [
          if (flacEligible.isNotEmpty)
            ContextMenuAction(
              icon: Icons.download_for_offline_outlined,
              label: '${l10n.queueFlacAction} (${flacEligible.length})',
              onSelected: () => _queueSelectedAsFlac(flacEligible),
            ),
          if (showPlayer && media.isNotEmpty)
            for (final next in [true, false])
              ContextMenuAction(
                icon: next ? Icons.playlist_play : Icons.queue_music,
                label: next ? l10n.trackPlayNext : l10n.trackAddToQueue,
                onSelected: () => _playSelectedFiles(media, playNext: next),
              ),
          if (widget.mode == LibraryTracksFolderMode.wishlist)
            ContextMenuAction(
              icon: Icons.download,
              label: '${l10n.settingsDownload} ($count)',
              onSelected: () => _downloadSelected(entries),
            ),
          if (deviceTransferSupported && localCount > 0)
            ContextMenuAction(
              icon: Icons.usb_rounded,
              label: l10n.deviceTransfer,
              onSelected: () => _transferSelected(media, count),
            ),
          ContextMenuAction(
            icon: Icons.playlist_add,
            label: '${l10n.collectionAddToPlaylist} ($count)',
            onSelected: () => _addSelectedToPlaylist(entries),
          ),
        ],
        if (widget.mode != LibraryTracksFolderMode.wishlist)
          desktopLinkTransferTrackActions(context, ref, [
            for (final entry in entries)
              if (selectedIds.contains(entry.key)) entry.track,
          ], onDone: exitSelectionMode),
        [
          ContextMenuAction(
            icon: Icons.remove_circle_outline,
            label: '$_removeLabel ($count)',
            destructive: true,
            onSelected: () => _removeSelected(entries),
          ),
          if (localCount > 0)
            ContextMenuAction(
              icon: Icons.delete_outline,
              label: l10n.selectionDeleteTracksCount(localCount),
              destructive: true,
              onSelected: () => _deleteSelectedFiles(media),
            ),
        ],
      ],
    );
  }

  CollectionSelectionBarBuilder _selectionBarBuilder(
    BuildContext context,
    ColorScheme colorScheme,
    List<CollectionTrackEntry> entries,
    List<String> ids,
  ) {
    final selectedCount = selectedIds.length;
    final isWishlist = widget.mode == LibraryTracksFolderMode.wishlist;
    final request = _selectedTrackFiles(entries);
    final files = selectedCount == 0
        ? const <PlayableMedia>[]
        : ref.watch(collectionTrackFilesProvider(request)).value ??
              const <PlayableMedia>[];
    final flacEligible = selectedCount == 0
        ? const <LocalLibraryItem>[]
        : ref.watch(collectionTrackFlacCandidatesProvider(request)).value ??
              const <LocalLibraryItem>[];
    final showPlayer = ref.watch(playerUiEnabledProvider);
    final localCount = files
        .where((item) => !item.isNetwork && !isCueVirtualPath(item.source))
        .map((item) => item.source)
        .toSet()
        .length;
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
                    : () => _queueSelectedAsFlac(flacEligible),
                colorScheme: colorScheme,
              ),
            SelectionActionButton(
              id: SelectionActionId.play,
              icon: Icons.play_arrow,
              label: context.l10n.tooltipPlay,
              onPressed: canPlay ? () => _playSelectedFiles(files) : null,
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
                      ? () => _playSelectedFiles(files, playNext: next)
                      : null,
                  colorScheme: colorScheme,
                ),
            if (isWishlist)
              SelectionActionButton(
                id: SelectionActionId.download,
                icon: Icons.download,
                label: '${context.l10n.settingsDownload} ($selectedCount)',
                onPressed: selectedCount > 0
                    ? () => _downloadSelected(entries)
                    : null,
                colorScheme: colorScheme,
              ),
            SelectionActionButton(
              id: SelectionActionId.addToPlaylist,
              icon: Icons.playlist_add,
              label: '${context.l10n.collectionAddToPlaylist} ($selectedCount)',
              onPressed: selectedCount > 0
                  ? () => _addSelectedToPlaylist(entries)
                  : null,
              colorScheme: colorScheme,
            ),
            if (deviceTransferSupported && localCount > 0)
              SelectionActionButton(
                id: SelectionActionId.transferToDevice,
                icon: Icons.usb_rounded,
                label: context.l10n.deviceTransfer,
                onPressed: canPlay
                    ? () => _transferSelected(files, selectedCount)
                    : null,
                colorScheme: colorScheme,
              ),
            // Removing entries keeps the files, so it stays a plain action.
            // Desktop keeps file deletion a toolbar button beside it, as in
            // the Library selection bar.
            SelectionActionButton(
              id: SelectionActionId.removeFromList,
              onPressed: selectedCount > 0
                  ? () => _removeSelected(entries)
                  : null,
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
                    : () => _deleteSelectedFiles(files),
              ),
          ],
        ),
        if (!isDesktopPlatform && localCount > 0) ...[
          const SizedBox(height: 8),
          DestructiveSelectionButton(
            count: _trackActionInProgress ? 0 : localCount,
            colorScheme: colorScheme,
            label: deleteLabel,
            onPressed: () => _deleteSelectedFiles(files),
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

  Widget _buildAppBar(
    BuildContext context,
    ColorScheme colorScheme,
    String title,
    List<CollectionTrackEntry> entries,
    UserPlaylistCollection? playlist,
  ) {
    final expandedHeight = calculateExpandedHeight(context);
    final customCoverPath = playlist?.coverImagePath;
    final isLovedMode = widget.mode == LibraryTracksFolderMode.loved;
    final isPlaylistMode = widget.mode == LibraryTracksFolderMode.playlist;
    final rawCoverUrl = isLovedMode ? null : _folderData.firstCover;
    // A stored file path can name a file this device does not have, so the
    // Library answers every cover that is not a web address.
    final coverUrl =
        isLovedMode || entries.isEmpty || collectionCoverIsPortable(rawCoverUrl)
        ? rawCoverUrl
        : ref
              .watch(localLibraryFirstCoverProvider(_folderData.coverRequest))
              .maybeWhen(data: (cover) => cover, orElse: () => rawCoverUrl);
    final hasCustomCover =
        customCoverPath != null && customCoverPath.isNotEmpty;
    final hasCoverUrl = coverUrl != null;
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
    Widget squarePlaceholder() => Container(
      color: colorScheme.surfaceContainerHighest,
      child: Icon(coverGlyph, size: 48, color: colorScheme.onSurfaceVariant),
    );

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
    final isLovedGrid =
        isLovedMode &&
        ref.watch(settingsProvider.select((s) => s.historyViewMode)) == 'grid';
    final sortable = !_editingOrder && !isSelectionMode && entries.length > 1;
    // Never beside a manual reorder.
    final findable = !_editingOrder && entries.length > 1;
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
      if (sortable && isDesktopPlatform && !isLovedMode)
        CollectionTrackSortButton(sortKey: _sortKey),
      // Phones: Share stays a button; Sort (except Loved) and the rest share More.
      // The desktop header adds its own More from [moreMenu].
      if (moreMenu != null && !isDesktopPlatform)
        Builder(
          builder: (toolbar) => HeaderShareMore(
            onShare: entries.isEmpty
                ? null
                : () => sharePlaylist(
                    toolbar,
                    name: title,
                    tracks: [for (final entry in entries) entry.track],
                  ),
            onMore: (button) => showHeaderMenu(
              button,
              groups: [
                [
                  if (sortable && !isLovedMode)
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
      paletteSource: coverUrl,
      blurAndScrimBackground: hasCustomCover || hasCoverUrl,
      coverBuilder: (context, coverSize) {
        if (hasCustomCover) {
          return CoverViewerTap(
            cover: customCoverPath,
            title: title,
            child: Image.file(
              File(customCoverPath),
              fit: BoxFit.cover,
              width: coverSize,
              height: coverSize,
              cacheWidth: cacheWidth,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => squarePlaceholder(),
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
      },
      meta: entries.isNotEmpty
          ? LinkKeptMetaRow(
              collection: _keptCollection(playlist),
              items: [
                HeaderMetaItem(
                  context.l10n.tracksCount(entries.length),
                  icon: plain ? null : _modeIcon(),
                ),
              ],
            )
          : null,
      // Play is the one wide action, between Download All and Shuffle.
      actions: entries.isEmpty || _editingOrder
          ? null
          : isLovedMode
          ? plain
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      _buildShuffleButton(),
                      _buildPlayAllCenterButton(_folderData.tracks),
                      if (!isSelectionMode) _buildViewToggleButton(isLovedGrid),
                    ],
                  )
                : ExpressiveButtonGroup(
                    flexible: const {1},
                    spacing: 8,
                    children: [
                      _buildShuffleButton(),
                      _buildPlayAllCenterButton(_folderData.tracks),
                      if (!isSelectionMode) _buildViewToggleButton(isLovedGrid),
                    ],
                  )
          : plain
          // Shuffle, Play, then Download All, as the album pages order them.
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                _buildShuffleButton(),
                _buildPlayAllCenterButton(_folderData.tracks),
                _buildDownloadAllCenterButton(_folderData.tracks),
              ],
            )
          : ExpressiveButtonGroup(
              flexible: const {1},
              spacing: 8,
              children: [
                _buildDownloadAllCenterButton(_folderData.tracks),
                _buildPlayAllCenterButton(_folderData.tracks),
                _buildShuffleButton(),
              ],
            ),
      appBarActions: [
        if (toolbarActions.isNotEmpty)
          HeaderToolbarGroup(children: toolbarActions),
      ],
      toolbarSearch: findable && isDesktopPlatform
          ? CollectionFindField(find: _find, title: title)
          : null,
      moreMenu: moreMenu,
      // Centered so the tight leading slot cannot stretch it; the computer
      // header of Mornye places its 36 pt button itself.
      leading: plain
          ? back(buttonSize: 36, iconSize: 18)
          : Center(child: back()),
    );
  }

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
      onPressed: tracks.isEmpty ? null : () => _playAll(tracks),
    );
  }

  Widget _buildDownloadAllCenterButton(List<Track> tracks) {
    return HeaderCircleButton(
      key: const ValueKey('collection-download-all'),
      icon: Icons.download_rounded,
      tooltip: context.l10n.downloadAllCount(tracks.length),
      tonal: true,
      onPressed: tracks.isEmpty ? null : () => _confirmDownloadAll(tracks),
    );
  }

  Widget _buildViewToggleButton(bool isGrid) => HeaderCircleButton(
    key: const ValueKey('collection-view-toggle'),
    icon: isGrid ? Icons.view_list : Icons.grid_view,
    tooltip: isGrid
        ? context.l10n.appearanceHistoryViewList
        : context.l10n.appearanceHistoryViewGrid,
    tonal: true,
    onPressed: () => ref
        .read(settingsProvider.notifier)
        .setHistoryViewMode(isGrid ? 'list' : 'grid'),
  );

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
    confirmDownloadAllDialog(
      context,
      tracks.length,
      () => _downloadAll(tracks),
    );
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
            onSelected: () => _editOrder(_savedEntries),
          ),
        if (isPlaylistMode) ...[
          ContextMenuAction(
            icon: Icons.edit_outlined,
            label: context.l10n.collectionRenamePlaylist,
            onSelected: () {
              final id = widget.playlistId ?? playlist?.id;
              if (id == null || id.isEmpty) return;
              _showRenamePlaylistDialog(context, id, playlist?.name ?? title);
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

  Future<void> _showRenamePlaylistDialog(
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

class _CollectionTrackGridCard extends ConsumerWidget {
  final CollectionTrackEntry entry;
  final String? artworkSource;
  final String? playlistId;
  final List<Track> folderTracks;
  final int trackIndex;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<Offset>? onContextMenu;

  const _CollectionTrackGridCard({
    super.key,
    required this.entry,
    this.artworkSource,
    required this.playlistId,
    required this.folderTracks,
    required this.trackIndex,
    required this.isSelectionMode,
    required this.isSelected,
    this.onTap,
    this.onLongPress,
    this.onContextMenu,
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
    final playback = ref.watch(
      catalogTrackPlaybackUiProvider(catalogTrackKey(track)),
    );
    final isCurrent = playback.isCurrent;
    final isPlaying = playback.isPlaying;
    void openDetails() => _openCollectionTrack(context, ref, track);
    Future<void> play() async {
      if (isCurrent) {
        ref.read(musicPlayerControllerProvider).togglePlayPause(isPlaying);
        return;
      }
      try {
        await _playList(ref, playlistId, folderTracks, trackIndex);
      } catch (error) {
        if (context.mounted) showCannotOpenFileSnackBar(context, error);
      }
    }

    return TrackGridCard(
      cover: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.maxWidth;
          final colorScheme = Theme.of(context).colorScheme;
          return TrackArtworkThumbnail(
            source: artworkSource ?? '',
            title: track.name,
            artist: track.artistName,
            album: track.albumName,
            size: size,
            child: LocalOrNetworkCoverImage(
              key: ValueKey(entry.key),
              url: effectiveCoverUrl ?? '',
              width: size,
              height: size,
              networkCacheWidth: (size * 2).toInt(),
              fadeInDuration: const Duration(milliseconds: 180),
              fadeOutDuration: const Duration(milliseconds: 90),
              songFile: artworkSource,
              placeholder: (_) => Container(
                width: size,
                height: size,
                color: colorScheme.surfaceContainerHighest,
                child: Icon(
                  Icons.music_note,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        },
      ),
      title: track.name,
      subtitle: Text(track.artistName),
      isSelected: isSelected,
      semanticLabel: context.l10n.a11yOpenTrackByArtist(
        track.name,
        track.artistName,
      ),
      overlays: [
        if (!isSelectionMode)
          PositionedDirectional(
            end: 4,
            bottom: 4,
            child: TrackGridPlayButton(
              tooltip: isPlaying
                  ? context.l10n.actionPause
                  : context.l10n.tooltipPlay,
              icon: isPlaying ? Icons.pause : Icons.play_arrow,
              onPressed: play,
            ),
          ),
      ],
      onTap: isSelectionMode
          ? onTap
          : songRowTap(ref, openDetails: openDetails, play: play),
      onLongPress: onLongPress,
      onContextMenu: onContextMenu,
    );
  }
}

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
      // The button reads its colours inside the row, which follow the fill
      // of the current track.
      trailing: hasFile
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
      child: Icon(Icons.music_note, color: colorScheme.onSurfaceVariant),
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
    final embeddedCoverPath =
        await DownloadedEmbeddedCoverResolver.resolveOrExtract(
          historyItem.filePath,
        );
    if (!context.mounted) return;
    await precacheMetadataBackdrop(
      context,
      embeddedCoverPath ?? historyItem.coverUrl,
    );
    if (!context.mounted) return;
    await Navigator.of(
      context,
    ).push(slidePageRoute<void>(page: TrackMetadataScreen(item: historyItem)));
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
